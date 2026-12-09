// Per-page undo/redo built from reversible edits. Each user action (a stroke,
// an eraser drag, a lasso move) is one entry, however many items it touched.
import 'model.dart';

/// A reversible change to a page's strokes, objects or paper.
class PageEdit {
  PageEdit({
    this.removedStrokes = const [],
    this.addedStrokes = const [],
    this.removedObjects = const [],
    this.addedObjects = const [],
    this.paperBefore,
    this.paperAfter,
    this.backgroundBefore,
    this.backgroundAfter,
  });

  final List<InkStroke> removedStrokes, addedStrokes;
  final List<InkObject> removedObjects, addedObjects;
  final Paper? paperBefore, paperAfter;
  final PageBackground? backgroundBefore, backgroundAfter;

  bool get isEmpty =>
      removedStrokes.isEmpty &&
      addedStrokes.isEmpty &&
      removedObjects.isEmpty &&
      addedObjects.isEmpty &&
      paperAfter == null &&
      backgroundAfter == null;

  PageEdit get inverse => PageEdit(
    removedStrokes: addedStrokes,
    addedStrokes: removedStrokes,
    removedObjects: addedObjects,
    addedObjects: removedObjects,
    paperBefore: paperAfter,
    paperAfter: paperBefore,
    backgroundBefore: backgroundAfter,
    backgroundAfter: backgroundBefore,
  );
}

/// Applies an edit in place. Items added with the id of a removed item take
/// its z-order position (moves and recolours keep stacking); removed items
/// whose original position is known are re-inserted there on undo.
void applyEdit(InkPage page, PageEdit e, {Map<String, int>? zHints}) {
  _applyList<InkStroke>(page.strokes, e.removedStrokes, e.addedStrokes, (s) => s.id, zHints);
  _applyList<InkObject>(page.objects, e.removedObjects, e.addedObjects, (o) => o.id, zHints);
  if (e.paperAfter != null) page.paper = e.paperAfter!.copy();
  if (e.backgroundAfter != null) page.background = e.backgroundAfter!;
  page.touch();
}

void _applyList<T>(List<T> list, List<T> removed, List<T> added, String Function(T) id, Map<String, int>? zHints) {
  if (removed.isEmpty && added.isEmpty) return;
  final removedIds = {for (final r in removed) id(r)};
  final positions = <String, int>{};
  for (var i = 0; i < list.length; i++) {
    final k = id(list[i]);
    if (removedIds.contains(k)) positions[k] = i;
  }
  final addedById = {for (final a in added) id(a): a};
  // Replace in place where ids match.
  final replaced = <String>{};
  for (final entry in positions.entries) {
    final a = addedById[entry.key];
    if (a != null) {
      list[entry.value] = a;
      replaced.add(entry.key);
    }
  }
  final toRemove = removedIds.difference(replaced);
  if (toRemove.isNotEmpty) {
    for (final k in toRemove) {
      zHints?[k] = positions[k] ?? -1;
    }
    list.removeWhere((x) => toRemove.contains(id(x)));
  }
  final fresh = [for (final a in added) if (!replaced.contains(id(a))) a];
  // Re-insert at remembered positions (ascending) when known, else on top.
  final withPos = <(int, T)>[], onTop = <T>[];
  for (final a in fresh) {
    final hint = zHints?[id(a)];
    if (hint != null && hint >= 0) {
      withPos.add((hint, a));
    } else {
      onTop.add(a);
    }
  }
  withPos.sort((x, y) => x.$1.compareTo(y.$1));
  for (final (pos, a) in withPos) {
    list.insert(pos.clamp(0, list.length), a);
  }
  list.addAll(onTop);
}

class PageHistory {
  PageHistory({this.limit = 200});
  final int limit;
  final List<List<PageEdit>> _undo = [], _redo = [];
  List<PageEdit>? _group;
  final Map<String, int> _zHints = {};

  bool get canUndo => _undo.isNotEmpty;
  bool get canRedo => _redo.isNotEmpty;
  int get undoDepth => _undo.length;

  /// Applies [e] to [page] and records it (inside the open group, if any).
  void apply(InkPage page, PageEdit e) {
    if (e.isEmpty) return;
    applyEdit(page, e, zHints: _zHints);
    if (_group != null) {
      _group!.add(e);
    } else {
      _push([e]);
    }
  }

  void beginGroup() => _group ??= [];

  void endGroup() {
    final g = _group;
    _group = null;
    if (g != null && g.isNotEmpty) _push(g);
  }

  void _push(List<PageEdit> entry) {
    _undo.add(entry);
    if (_undo.length > limit) _undo.removeAt(0);
    _redo.clear();
  }

  bool undo(InkPage page) {
    endGroup();
    if (_undo.isEmpty) return false;
    final entry = _undo.removeLast();
    for (final e in entry.reversed) {
      applyEdit(page, e.inverse, zHints: _zHints);
    }
    _redo.add(entry);
    return true;
  }

  bool redo(InkPage page) {
    if (_redo.isEmpty) return false;
    final entry = _redo.removeLast();
    for (final e in entry) {
      applyEdit(page, e, zHints: _zHints);
    }
    _undo.add(entry);
    return true;
  }

  void clear() {
    _undo.clear();
    _redo.clear();
    _group = null;
  }
}
