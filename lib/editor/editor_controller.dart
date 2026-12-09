// State and editing operations for one open notebook. The canvas widget
// handles input and painting; everything that changes a page goes through
// here so undo, the spatial index, the tile cache and saving stay in step.
import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../data/library.dart';
import '../data/local_store.dart';
import '../data/notebook.dart';
import '../ink/geometry.dart';
import '../ink/history.dart';
import '../ink/model.dart';
import '../ink/render.dart';
import 'tools.dart';

class Selection {
  Selection({required this.pageId, required this.strokeIds, required this.objectIds, required this.bounds});
  final String pageId;
  final Set<String> strokeIds, objectIds;

  /// Bounds of the selected items before the pending transform.
  Rect bounds;

  /// Transform being dragged (not yet committed).
  Affine pending = Affine.identity;
  bool lifted = false;
  bool get isEmpty => strokeIds.isEmpty && objectIds.isEmpty;
}

/// App-wide clipboard for strokes/objects (also mirrored to the system
/// clipboard as JSON so pasting works across notebooks).
class InkClipboard {
  static List<InkStroke> strokes = [];
  static List<InkObject> objects = [];
  static bool get isEmpty => strokes.isEmpty && objects.isEmpty;
  static const mime = 'application/x-noemt-ink+json';
}

class EditorController extends ChangeNotifier {
  EditorController({required this.store, required this.library, required this.notebook, required this.tools, ImageSource? images})
    : images = images ?? NoImages() {
    _sub = store.changes.listen(_onStoreChange);
  }

  final LocalStore store;
  final Library library;
  Notebook notebook;
  final ToolState tools;
  final ImageSource images;

  final Map<String, PageMeta> _metas = {};
  final Map<String, PageScene> _scenes = {};
  final Map<String, PageHistory> _histories = {};
  final Map<String, Future<PageScene?>> _loading = {};
  final Map<String, Timer> _saveTimers = {};
  final TileCache tiles = TileCache();
  late final StreamSubscription<String> _sub;

  /// Repaint signal for committed content.
  final ValueNotifier<int> contentTick = ValueNotifier(0);

  /// Repaint signal for the overlay (live stroke, selection, laser...).
  final ValueNotifier<int> overlayTick = ValueNotifier(0);

  String? activePageId;
  Selection? selection;
  String? editingTextId;
  bool loaded = false;
  Object? loadError;

  /// Called after each committed edit (recognition, sync scheduling).
  void Function(String pageId)? onPageEdited;

  /// ms since the active audio recording mark began, or null when not recording.
  int? Function()? audioOffsetMs;

  List<String> get pageIds => notebook.pageOrder;
  PageMeta? meta(String id) => _metas[id];
  PageScene? scene(String id) => _scenes[id];
  PageHistory history(String id) => _histories.putIfAbsent(id, PageHistory.new);
  bool get canUndo => activePageId != null && history(activePageId!).canUndo;
  bool get canRedo => activePageId != null && history(activePageId!).canRedo;
  int get activeIndex => activePageId == null ? 0 : math.max(0, pageIds.indexOf(activePageId!));

  Future<void> load() async {
    try {
      final fresh = await store.notebook(notebook.id);
      if (fresh != null) notebook = fresh;
      await _reloadMetas();
      // Repair: pages present locally but missing from pageOrder (e.g. after a
      // merge) are appended; ids without a page are dropped.
      activePageId ??= pageIds.isEmpty ? null : pageIds.first;
      loaded = true;
      loadError = null;
    } catch (e) {
      loadError = e;
    }
    notifyListeners();
  }

  Future<void> _reloadMetas() async {
    final metas = await store.pageMetas(notebook.id);
    _metas
      ..clear()
      ..addEntries(metas.map((m) => MapEntry(m.id, m)));
    final known = notebook.pageOrder.where(_metas.containsKey).toList();
    final orphans = metas.map((m) => m.id).where((id) => !known.contains(id)).toList();
    if (known.length != notebook.pageOrder.length || orphans.isNotEmpty) {
      notebook.pageOrder = [...known, ...orphans];
      if (notebook.pageOrder.isEmpty) {
        await library.addPage(notebook);
        return _reloadMetas();
      }
      await store.saveNotebook(notebook);
    }
  }

  void _onStoreChange(String what) async {
    // Remote changes (sync) for this notebook: reload what is not being edited.
    if (what == 'notebooks') {
      final fresh = await store.notebook(notebook.id);
      if (fresh != null && fresh.updatedAt != notebook.updatedAt && _saveTimers.isEmpty) {
        notebook = fresh;
        await _reloadMetas();
        notifyListeners();
      }
    }
  }

  /// Called by the sync engine after it replaced a page from the server.
  Future<void> reloadPage(String id) async {
    if (_saveTimers.containsKey(id)) return; // local edits win until saved
    _scenes.remove(id);
    _histories.remove(id);
    tiles.evictPage(id);
    final m = await store.pageMeta(id);
    if (m != null) _metas[id] = m;
    await ensureLoaded(id);
    _repaint();
  }

  Future<PageScene?> ensureLoaded(String id) {
    final s = _scenes[id];
    if (s != null) return Future.value(s);
    return _loading[id] ??= () async {
      try {
        final page = await store.loadPage(id);
        if (page == null) return null;
        final scene = PageScene(page);
        _scenes[id] = scene;
        _evictFarScenes();
        contentTick.value++;
        notifyListeners();
        return scene;
      } finally {
        _loading.remove(id);
      }
    }();
  }

  void _evictFarScenes() {
    if (_scenes.length <= 12) return;
    final center = activeIndex;
    final far = _scenes.keys.where((id) {
      final i = pageIds.indexOf(id);
      return (i - center).abs() > 4 && !_saveTimers.containsKey(id) && !(_histories[id]?.canUndo ?? false);
    }).toList();
    for (final id in far.take(_scenes.length - 12)) {
      _scenes.remove(id);
      tiles.evictPage(id);
    }
  }

  double pageHeight(String id) => _scenes[id]?.height ?? _metas[id]?.contentHeight ?? 842;
  double pageWidth(String id) => _scenes[id]?.page.paper.size.w ?? _metas[id]?.width ?? 595;

  void setActivePage(String id) {
    if (activePageId == id) return;
    activePageId = id;
    notifyListeners();
  }

  void _repaint() {
    contentTick.value++;
    overlayTick.value++;
  }

  // ---------------------------------------------------------------- edits
  void _commit(String pageId, PageEdit e, {bool group = false}) {
    final scene = _scenes[pageId];
    if (scene == null || e.isEmpty) return;
    final h = history(pageId);
    if (group) h.beginGroup();
    h.apply(scene.page, e);
    scene.sync(removed: e.removedStrokes, added: e.addedStrokes, rects: [
      for (final o in e.removedObjects) o.bounds.inflate(4),
      for (final o in e.addedObjects) o.bounds.inflate(4),
    ]);
    if (e.paperAfter != null || e.backgroundAfter != null) scene.invalidateAll();
    activePageId = pageId;
    _scheduleSave(pageId);
    _repaint();
    notifyListeners();
  }

  void endGroup(String pageId) => history(pageId).endGroup();

  void addStroke(String pageId, InkStroke s) => _commit(pageId, PageEdit(addedStrokes: [s]));

  /// Stroke eraser: removes every stroke the sweep touches (one undo step per drag).
  void eraseStrokes(String pageId, Offset from, Offset to, double radius) {
    final scene = _scenes[pageId];
    if (scene == null) return;
    final area = Rect.fromPoints(from, to).inflate(radius + 20);
    final hits = [for (final s in scene.strokesIn(area)) if (strokeHitsSweep(s, from, to, radius)) s];
    if (hits.isEmpty) return;
    _commit(pageId, PageEdit(removedStrokes: hits), group: true);
  }

  /// Pixel eraser: cuts strokes where the eraser passes.
  void erasePixels(String pageId, Offset from, Offset to, double radius) {
    final scene = _scenes[pageId];
    if (scene == null) return;
    final area = Rect.fromPoints(from, to).inflate(radius + 20);
    final removed = <InkStroke>[], added = <InkStroke>[];
    for (final s in scene.strokesIn(area)) {
      final pieces = eraseFromStroke(s, from, to, radius, newId);
      if (pieces == null) continue;
      removed.add(s);
      added.addAll(pieces);
    }
    if (removed.isEmpty) return;
    _commit(pageId, PageEdit(removedStrokes: removed, addedStrokes: added), group: true);
  }

  bool undo() {
    final id = activePageId;
    final scene = id == null ? null : _scenes[id];
    if (scene == null) return false;
    clearSelection();
    final ok = history(id!).undo(scene.page);
    if (ok) _afterHistory(id, scene);
    return ok;
  }

  bool redo() {
    final id = activePageId;
    final scene = id == null ? null : _scenes[id];
    if (scene == null) return false;
    clearSelection();
    final ok = history(id!).redo(scene.page);
    if (ok) _afterHistory(id, scene);
    return ok;
  }

  void _afterHistory(String id, PageScene scene) {
    scene.rebuildIndex();
    _scheduleSave(id);
    _repaint();
    notifyListeners();
  }

  // ------------------------------------------------------------ selection
  void selectLasso(String pageId, List<Offset> polygon) {
    final scene = _scenes[pageId];
    if (scene == null || polygon.length < 3) return;
    final box = polygon.skip(1).fold(Rect.fromPoints(polygon.first, polygon.first), (r, p) => r.expandToInclude(Rect.fromPoints(p, p)));
    final strokes = {for (final s in scene.strokesIn(box)) if (lassoSelectsStroke(polygon, s)) s.id};
    final objects = {for (final o in scene.page.objects) if (lassoSelectsObject(polygon, o)) o.id};
    _setSelection(pageId, strokes, objects);
  }

  void selectObject(String pageId, String objectId) => _setSelection(pageId, {}, {objectId});

  void selectAll(String pageId) {
    final scene = _scenes[pageId];
    if (scene == null) return;
    _setSelection(pageId, {for (final s in scene.page.strokes) s.id}, {for (final o in scene.page.objects) o.id});
  }

  void _setSelection(String pageId, Set<String> strokes, Set<String> objects) {
    _dropLift();
    if (strokes.isEmpty && objects.isEmpty) {
      selection = null;
    } else {
      selection = Selection(pageId: pageId, strokeIds: strokes, objectIds: objects, bounds: _boundsOf(pageId, strokes, objects));
      activePageId = pageId;
    }
    overlayTick.value++;
    notifyListeners();
  }

  Rect _boundsOf(String pageId, Set<String> strokes, Set<String> objects) {
    final scene = _scenes[pageId]!;
    Rect? r;
    for (final s in scene.page.strokes) {
      if (strokes.contains(s.id)) r = r == null ? s.bounds : r.expandToInclude(s.bounds);
    }
    for (final o in scene.page.objects) {
      if (objects.contains(o.id)) r = r == null ? o.bounds : r.expandToInclude(o.bounds);
    }
    return r ?? Rect.zero;
  }

  List<InkStroke> selectedStrokes() {
    final sel = selection;
    final scene = sel == null ? null : _scenes[sel.pageId];
    if (scene == null) return const [];
    return [for (final s in scene.page.strokes) if (sel!.strokeIds.contains(s.id)) s];
  }

  List<InkObject> selectedObjects() {
    final sel = selection;
    final scene = sel == null ? null : _scenes[sel.pageId];
    if (scene == null) return const [];
    return [for (final o in scene.page.objects) if (sel!.objectIds.contains(o.id)) o];
  }

  void clearSelection() {
    if (selection == null) return;
    _dropLift();
    selection = null;
    overlayTick.value++;
    notifyListeners();
  }

  /// Hides the selection from the tile layer while it is dragged.
  void beginTransform() {
    final sel = selection;
    final scene = sel == null ? null : _scenes[sel.pageId];
    if (sel == null || scene == null || sel.lifted) return;
    sel.lifted = true;
    sel.pending = Affine.identity;
    scene.lift({...sel.strokeIds, ...sel.objectIds}, sel.bounds.inflate(4));
    _repaint();
  }

  void updateTransform(Affine m) {
    final sel = selection;
    if (sel == null) return;
    sel.pending = m;
    overlayTick.value++;
  }

  void commitTransform() {
    final sel = selection;
    final scene = sel == null ? null : _scenes[sel.pageId];
    if (sel == null || scene == null) return;
    final m = sel.pending;
    final before = sel.bounds;
    final strokes = selectedStrokes(), objects = selectedObjects();
    sel.pending = Affine.identity;
    sel.lifted = false;
    scene.drop(before.inflate(4));
    if (!m.isIdentity) {
      _commit(
        sel.pageId,
        PageEdit(
          removedStrokes: strokes,
          addedStrokes: [for (final s in strokes) transformStroke(s, m)],
          removedObjects: objects,
          addedObjects: [for (final o in objects) transformObject(o, m)],
        ),
      );
      sel.bounds = _boundsOf(sel.pageId, sel.strokeIds, sel.objectIds);
    }
    _repaint();
    notifyListeners();
  }

  void _dropLift() {
    final sel = selection;
    if (sel == null || !sel.lifted) return;
    _scenes[sel.pageId]?.drop(sel.bounds.inflate(4));
    sel.lifted = false;
    contentTick.value++;
  }

  void deleteSelection() {
    final sel = selection;
    if (sel == null) return;
    final strokes = selectedStrokes(), objects = selectedObjects();
    _dropLift();
    selection = null;
    _commit(sel.pageId, PageEdit(removedStrokes: strokes, removedObjects: objects));
  }

  void recolorSelection(String hex) {
    final sel = selection;
    if (sel == null) return;
    final strokes = selectedStrokes(), objects = selectedObjects();
    _commit(
      sel.pageId,
      PageEdit(
        removedStrokes: strokes,
        addedStrokes: [for (final s in strokes) s.copyWith(color: hex)],
        removedObjects: [for (final o in objects) if (o.type == 'text' || o.type == 'sticker' || o.type == 'tape') o],
        addedObjects: [
          for (final o in objects)
            if (o.type == 'text' || o.type == 'sticker' || o.type == 'tape') o.copyWith(props: {...o.props, 'color': hex}),
        ],
      ),
    );
  }

  /// Duplicates the selection, offset by 24 units, and selects the copy.
  void duplicateSelection() {
    final sel = selection;
    if (sel == null) return;
    final m = Affine.translate(24, 24);
    final strokes = [for (final s in selectedStrokes()) transformStroke(s, m, newId: newId())];
    final objects = [for (final o in selectedObjects()) transformObject(o, m, newId: newId())];
    _dropLift();
    _commit(sel.pageId, PageEdit(addedStrokes: strokes, addedObjects: objects));
    _setSelection(sel.pageId, {for (final s in strokes) s.id}, {for (final o in objects) o.id});
  }

  Future<void> copySelection() async {
    InkClipboard.strokes = selectedStrokes();
    InkClipboard.objects = selectedObjects();
    await Clipboard.setData(ClipboardData(
      text: jsonEncode({
        'type': InkClipboard.mime,
        'strokes': [for (final s in InkClipboard.strokes) s.toJson()],
        'objects': [for (final o in InkClipboard.objects) o.toJson()],
      }),
    ));
  }

  Future<void> cutSelection() async {
    await copySelection();
    deleteSelection();
  }

  /// Pastes the clipboard centred at [at] (page units) on [pageId].
  Future<bool> paste(String pageId, Offset at) async {
    var strokes = InkClipboard.strokes, objects = InkClipboard.objects;
    try {
      final data = await Clipboard.getData(Clipboard.kTextPlain);
      final text = data?.text;
      if (text != null && text.contains(InkClipboard.mime)) {
        final j = jsonDecode(text) as Map<String, dynamic>;
        strokes = [for (final s in j['strokes'] as List) InkStroke.fromJson((s as Map).cast<String, dynamic>())];
        objects = [for (final o in j['objects'] as List) InkObject.fromJson((o as Map).cast<String, dynamic>())];
      }
    } catch (_) {
      // System clipboard unavailable or foreign content: use the app clipboard.
    }
    if (strokes.isEmpty && objects.isEmpty) return false;
    Rect? box;
    for (final s in strokes) {
      box = box == null ? s.bounds : box.expandToInclude(s.bounds);
    }
    for (final o in objects) {
      box = box == null ? o.bounds : box.expandToInclude(o.bounds);
    }
    final m = Affine.translate(at.dx - box!.center.dx, at.dy - box.center.dy);
    final ns = [for (final s in strokes) transformStroke(s, m, newId: newId())];
    final no = [for (final o in objects) transformObject(o, m, newId: newId())];
    _commit(pageId, PageEdit(addedStrokes: ns, addedObjects: no));
    _setSelection(pageId, {for (final s in ns) s.id}, {for (final o in no) o.id});
    return true;
  }

  // -------------------------------------------------------------- objects
  void addObject(String pageId, InkObject o, {bool select = true}) {
    _commit(pageId, PageEdit(addedObjects: [o]));
    if (select) selectObject(pageId, o.id);
  }

  void replaceObject(String pageId, InkObject before, InkObject after) =>
      _commit(pageId, PageEdit(removedObjects: [before], addedObjects: [after]));

  void removeObject(String pageId, InkObject o) => _commit(pageId, PageEdit(removedObjects: [o]));

  InkObject? objectAt(String pageId, Offset p, {String? type}) {
    final scene = _scenes[pageId];
    if (scene == null) return null;
    for (final o in scene.page.objects.reversed) {
      if ((type == null || o.type == type) && objectHits(o, p, 4)) return o;
    }
    return null;
  }

  void toggleTape(String pageId, InkObject tape) =>
      replaceObject(pageId, tape, tape.copyWith(props: {...tape.props, 'hidden': !tape.hidden}));

  /// Reveals or covers every tape on the page.
  void setAllTape(String pageId, bool hidden) {
    final scene = _scenes[pageId];
    if (scene == null) return;
    final tapes = [for (final o in scene.page.objects) if (o.type == 'tape' && o.hidden != hidden) o];
    if (tapes.isEmpty) return;
    _commit(pageId, PageEdit(removedObjects: tapes, addedObjects: [for (final t in tapes) t.copyWith(props: {...t.props, 'hidden': hidden})]));
  }

  // ---------------------------------------------------------------- paper
  void setPaper(String pageId, {String? template, String? color, PaperSize? size}) {
    final scene = _scenes[pageId];
    if (scene == null) return;
    final before = scene.page.paper.copy();
    final after = before.copy()
      ..template = template ?? before.template
      ..color = color ?? before.color
      ..size = size ?? before.size;
    _commit(pageId, PageEdit(paperBefore: before, paperAfter: after));
    tiles.evictPage(pageId);
  }

  /// Applies a paper template/colour to every page in the notebook.
  Future<void> setPaperForAll({String? template, String? color}) async {
    for (final id in pageIds) {
      final scene = await ensureLoaded(id);
      if (scene == null) continue;
      setPaper(id, template: template, color: color);
    }
  }

  // ---------------------------------------------------------------- pages
  Future<String> addPage({int? at, String? template, PaperSize? size}) async {
    await flush();
    final page = await library.addPage(notebook, at: at ?? activeIndex + 1, template: template, size: size);
    await _reloadMetas();
    activePageId = page.id;
    notifyListeners();
    return page.id;
  }

  Future<void> duplicatePage(String id) async {
    await flush();
    final copy = await library.duplicatePage(notebook, id);
    await _reloadMetas();
    if (copy != null) activePageId = copy.id;
    notifyListeners();
  }

  Future<void> deletePage(String id) async {
    _saveTimers.remove(id)?.cancel();
    clearSelection();
    final idx = pageIds.indexOf(id);
    await library.deletePage(notebook, id);
    _scenes.remove(id);
    _histories.remove(id);
    tiles.evictPage(id);
    await _reloadMetas();
    activePageId = pageIds[math.min(idx, pageIds.length - 1).clamp(0, pageIds.length - 1)];
    notifyListeners();
  }

  /// Moves page [from] so that it ends up at index [to] (after removal).
  Future<void> reorderPages(int from, int to) async {
    final order = List.of(pageIds);
    final id = order.removeAt(from);
    order.insert(to.clamp(0, order.length), id);
    await library.reorderPages(notebook, order);
    notifyListeners();
    _repaint();
  }

  Future<void> rotatePage(String id) async {
    await flush();
    clearSelection();
    await library.rotatePage(id);
    _scenes.remove(id);
    _histories.remove(id);
    tiles.evictPage(id);
    final m = await store.pageMeta(id);
    if (m != null) _metas[id] = m;
    await ensureLoaded(id);
    notifyListeners();
    _repaint();
  }

  Future<void> movePageTo(String id, Notebook target) async {
    await flush();
    await library.movePageTo(notebook, id, target);
    _scenes.remove(id);
    await _reloadMetas();
    activePageId = pageIds.isEmpty ? null : pageIds.first;
    notifyListeners();
  }

  /// Updates text recognised from handwriting (not an undoable edit).
  void setRecognizedText(String pageId, String text) {
    final scene = _scenes[pageId];
    if (scene == null || scene.page.recognizedText == text) return;
    scene.page.recognizedText = text;
    _scheduleSave(pageId);
  }

  void addAudioMark(String pageId, AudioMark mark) {
    final scene = _scenes[pageId];
    if (scene == null) return;
    scene.page.audioMarks.add(mark);
    _scheduleSave(pageId);
    notifyListeners();
  }

  // ---------------------------------------------------------------- saving
  void _scheduleSave(String pageId) {
    _saveTimers[pageId]?.cancel();
    _saveTimers[pageId] = Timer(const Duration(milliseconds: 600), () => _save(pageId));
  }

  Future<void> _save(String pageId) async {
    _saveTimers.remove(pageId)?.cancel();
    final scene = _scenes[pageId];
    if (scene == null) return;
    await store.savePage(scene.page);
    _metas[pageId] = PageMeta.of(scene.page);
    // Notebook updatedAt drives library sorting.
    notebook.touch();
    await store.saveNotebook(notebook);
    onPageEdited?.call(pageId);
  }

  bool get hasUnsavedChanges => _saveTimers.isNotEmpty;

  Future<void> flush() async {
    final ids = _saveTimers.keys.toList();
    for (final id in ids) {
      await _save(id);
    }
  }

  @override
  void dispose() {
    for (final t in _saveTimers.values) {
      t.cancel();
    }
    // Best effort: persist pending edits.
    for (final id in _saveTimers.keys) {
      final s = _scenes[id];
      if (s != null) store.savePage(s.page);
    }
    _saveTimers.clear();
    _sub.cancel();
    tiles.clear();
    contentTick.dispose();
    overlayTick.dispose();
    super.dispose();
  }
}
