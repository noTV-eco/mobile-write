// Notebook editor: canvas + tool palette + page sidebar + audio bar.
import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart' as picker;
import 'package:material_ui/material_ui.dart';

import '../app_services.dart';
import '../audio/audio_sync.dart';
import '../data/notebook.dart';
import '../data/settings.dart';
import '../editor/editor_controller.dart';
import '../editor/ink_canvas.dart';
import '../editor/tools.dart';
import '../export/exporter.dart';
import '../ink/model.dart';
import '../ink/render.dart';
import '../l10n/app_strings.dart';
import '../l10n/l10n.dart';
import '../pdf/pdf_engine.dart';
import '../recognition/recognizer.dart';
import '../theme.dart';
import 'image_crop.dart';
import 'page_sidebar.dart';
import 'paper.dart';
import 'presentation_screen.dart';
import 'sheets.dart';
import 'state_views.dart';
import 'sync_status.dart';
import 'tool_palette.dart';

class EditorScreen extends StatefulWidget {
  const EditorScreen({super.key, required this.notebook, this.embedded = false, this.onClose});
  final Notebook notebook;

  /// Right pane of the tablet split view (no back button).
  final bool embedded;
  final VoidCallback? onClose;

  @override
  State<EditorScreen> createState() => _EditorScreenState();
}

class _EditorScreenState extends State<EditorScreen> with WidgetsBindingObserver {
  late EditorController c;
  late ToolState tools;
  final _canvasKey = GlobalKey<InkCanvasState>();
  late AppServices sv;
  bool _sidebar = false;
  bool _init = false;
  RecognitionIndexer? _indexer;
  Offset? _paletteDrag;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_init) return;
    _init = true;
    sv = context.services;
    tools = ToolState(sv.settings);
    c = EditorController(store: sv.store, library: sv.library, notebook: widget.notebook, tools: tools, images: sv.images);
    c.audioOffsetMs = sv.audio.currentOffsetMs;
    c.onPageEdited = _onPageEdited;
    sv.images.addListener(_onImages);
    sv.sync.onRemoteChanges = _onRemote;
    _indexer = RecognitionIndexer(sv.recognition);
    WidgetsBinding.instance.addObserver(this);
    _sidebar = MediaQuery.sizeOf(context).width >= Breakpoints.split && !widget.embedded;
    c.load();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    sv.images.removeListener(_onImages);
    if (sv.sync.onRemoteChanges == _onRemote) sv.sync.onRemoteChanges = null;
    _indexer?.dispose();
    if (sv.audio.state != RecorderState.idle) _stopRecording();
    sv.audio.closePlayer();
    c.flush();
    c.dispose();
    tools.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused || state == AppLifecycleState.inactive) c.flush();
  }

  void _onImages() {
    // A background or image finished loading: re-render affected pages.
    for (final id in c.pageIds) {
      final scene = c.scene(id);
      if (scene != null && (scene.page.background.type != 'none' || scene.page.objects.any((o) => o.type == 'image'))) scene.invalidateAll();
    }
    c.contentTick.value++;
  }

  void _onRemote(Set<String> pages, Set<String> notebooks) {
    for (final id in pages) {
      if (c.pageIds.contains(id) || c.scene(id) != null) c.reloadPage(id);
    }
    if (notebooks.contains(c.notebook.id)) c.load();
  }

  void _onPageEdited(String pageId) {
    if (!sv.settings.recognition) return;
    if (sv.recognition.readyLanguage(_langs) == null) return;
    _indexer?.schedule(pageId, () => c.scene(pageId)!.page, _langs, (text) => c.setRecognizedText(pageId, text));
  }

  List<String> get _langs {
    final ui = context.s.lang;
    final pref = sv.settings.recognitionLanguages;
    return [ui, ...pref.where((l) => l != ui)];
  }

  InkCanvasState? get canvas => _canvasKey.currentState;

  // ------------------------------------------------------------- actions
  Future<void> _rename() async {
    final s = context.s;
    final t = await promptText(context, title: s.tr('rename'), initial: c.notebook.title, action: s.tr('save'), cancel: s.tr('cancel'));
    if (t == null || t.isEmpty) return;
    await sv.library.rename(c.notebook, t);
    setState(() {});
  }

  Future<void> _pageAction(String id, PageAction a) async {
    final s = context.s;
    switch (a) {
      case PageAction.addAfter:
        final nid = await c.addPage(at: c.pageIds.indexOf(id) + 1);
        _jumpSoon(nid);
      case PageAction.duplicate:
        await c.duplicatePage(id);
        _jumpSoon(c.activePageId!);
      case PageAction.delete:
        final ok = await confirm(context, title: s.tr('delete_page_q'), message: s.tr('delete_page_msg'), action: s.tr('delete'), cancel: s.tr('cancel'), destructive: true);
        if (ok) await c.deletePage(id);
      case PageAction.rotate:
        await c.rotatePage(id);
      case PageAction.moveUp:
        final i = c.pageIds.indexOf(id);
        await c.reorderPages(i, i - 1);
      case PageAction.moveDown:
        final i = c.pageIds.indexOf(id);
        await c.reorderPages(i, i + 1);
      case PageAction.paper:
        c.setActivePage(id);
        await _paper();
      case PageAction.moveToNotebook:
        await _movePage(id);
    }
  }

  void _jumpSoon(String id) => WidgetsBinding.instance.addPostFrameCallback((_) => canvas?.jumpToPage(id));

  Future<void> _movePage(String id) async {
    final s = context.s;
    final all = (await sv.store.notebooks()).where((n) => !n.trashed && n.id != c.notebook.id).toList();
    if (!mounted) return;
    if (all.isEmpty) {
      showMessage(context, s.tr('no_other_notebooks'));
      return;
    }
    final target = await showModalBottomSheet<Notebook>(
      context: context,
      builder: (ctx) => SafeArea(
        child: ListView(shrinkWrap: true, children: [
          SheetTitle(s.tr('move_to_notebook')),
          for (final nb in all)
            ListTile(
              contentPadding: const EdgeInsets.symmetric(horizontal: Space.xl),
              leading: SizedBox(width: 30, height: 40, child: NotebookCover(color: coverColorOf(nb.cover), compact: true, favorite: nb.favorite)),
              title: Text(nb.title.isEmpty ? s.tr('untitled') : nb.title, maxLines: 1, overflow: TextOverflow.ellipsis),
              subtitle: nb.subject.isEmpty ? null : Text(nb.subject),
              onTap: () => Navigator.pop(ctx, nb),
            ),
          const SizedBox(height: Space.md),
        ]),
      ),
    );
    if (target == null) return;
    await c.movePageTo(id, target);
    if (mounted) showMessage(context, s.tr('page_moved', {'title': target.title}));
  }

  Future<void> _paper() async {
    final id = c.activePageId;
    final scene = id == null ? null : await c.ensureLoaded(id);
    if (scene == null || !mounted) return;
    final choice = await showPaperSheet(context, scene.page.paper, hasBackground: scene.page.background.type != 'none');
    if (choice == null) return;
    var size = choice.size;
    if (size != null && size.presetName == scene.page.paper.size.presetName) size = null;
    if (choice.applyAll) {
      await c.setPaperForAll(template: choice.template, color: choice.color);
      if (size != null) c.setPaper(id!, size: size);
    } else {
      c.setPaper(id!, template: choice.template, color: choice.color, size: size);
    }
  }

  (String, Offset) _insertPoint() {
    final v = canvas?.viewportCenter();
    if (v != null) return v;
    final id = c.activePageId ?? c.pageIds.first;
    return (id, Offset(c.pageWidth(id) / 2, 200));
  }

  Future<void> _insertImage() async {
    final s = context.s;
    final source = await showModalBottomSheet<String>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          SheetTitle(s.tr('insert_image')),
          SheetAction(icon: Icons.photo_camera_outlined, title: s.tr('camera'), onTap: () => Navigator.pop(ctx, 'camera')),
          SheetAction(icon: Icons.photo_library_outlined, title: s.tr('gallery'), onTap: () => Navigator.pop(ctx, 'gallery')),
          SheetAction(icon: Icons.note_add_outlined, color: Theme.of(ctx).colorScheme.secondary, title: s.tr('image_as_page'), onTap: () => Navigator.pop(ctx, 'page')),
          SheetAction(icon: Icons.picture_as_pdf_outlined, color: Theme.of(ctx).colorScheme.error, title: s.tr('insert_pdf_pages'), onTap: () => Navigator.pop(ctx, 'pdf')),
          const SizedBox(height: Space.md),
        ]),
      ),
    );
    if (source == null || !mounted) return;
    if (source == 'pdf') return _insertPdf();
    try {
      final picked = await picker.ImagePicker().pickImage(source: source == 'camera' ? picker.ImageSource.camera : picker.ImageSource.gallery, maxWidth: 3000, maxHeight: 3000, imageQuality: 88);
      if (picked == null || !mounted) return;
      final bytes = await picked.readAsBytes();
      final codec = await ui.instantiateImageCodec(bytes);
      final img = (await codec.getNextFrame()).image;
      final pixel = Size(img.width.toDouble(), img.height.toDouble());
      if (!mounted) return;
      final mime = picked.mimeType ?? (picked.path.toLowerCase().endsWith('.png') ? 'image/png' : 'image/jpeg');
      if (source == 'page') {
        img.dispose();
        final id = await importImagePage(library: sv.library, store: sv.store, into: c.notebook, bytes: bytes, mime: mime, pixelSize: pixel, atIndex: c.activeIndex + 1);
        await c.load();
        _jumpSoon(id);
        return;
      }
      final crop = await showImageCrop(context, img);
      img.dispose();
      if (crop == null || !mounted) return;
      final assetId = await sv.store.putAsset(bytes, mime);
      final (pageId, at) = _insertPoint();
      final aspect = (pixel.width * crop.width) / math.max(1, pixel.height * crop.height);
      final w = math.min(320.0, c.pageWidth(pageId) * 0.6);
      final h = w / aspect;
      c.addObject(
        pageId,
        InkObject(id: newId(), type: 'image', x: at.dx - w / 2, y: at.dy - h / 2, w: w, h: h, props: {
          'assetId': assetId,
          if (crop != const Rect.fromLTWH(0, 0, 1, 1)) 'crop': {'x': crop.left, 'y': crop.top, 'w': crop.width, 'h': crop.height},
        }),
      );
      tools.select(EditorTool.lasso);
    } catch (e) {
      if (mounted) showMessage(context, friendlyError(s, e));
    }
  }

  Future<void> _insertPdf() async {
    final s = context.s;
    try {
      final res = await FilePicker.pickFiles(type: FileType.custom, allowedExtensions: ['pdf']);
      final f = res.firstOrNull;
      if (f == null) return;
      final bytes = await f.readAsBytes();
      await c.flush();
      final r = await importPdf(library: sv.library, store: sv.store, engine: sv.pdf, bytes: bytes, title: f.name, into: c.notebook, atIndex: c.activeIndex + 1);
      await c.load();
      if (r.pageIds.isNotEmpty) _jumpSoon(r.pageIds.first);
      if (mounted) showMessage(context, s.tr('import_done', {'count': r.pageIds.length}));
    } catch (e) {
      if (mounted) showMessage(context, friendlyError(s, e));
    }
  }

  Future<void> _insertSticker() async {
    final s = context.s;
    final name = await showModalBottomSheet<String>(
      context: context,
      builder: (ctx) => Padding(
        padding: const EdgeInsets.fromLTRB(Space.lg, 0, Space.lg, Space.xl),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          SheetTitle(s.tr('insert_sticker'), padding: const EdgeInsets.fromLTRB(Space.sm, 0, Space.sm, Space.md)),
          Wrap(spacing: Space.sm, runSpacing: Space.sm, children: [
            for (final e in stickers.entries)
              Tooltip(
                message: s.tr('sticker_${e.key}'),
                child: InkResponse(
                  onTap: () => Navigator.pop(ctx, e.key),
                  radius: 32,
                  child: SizedBox(width: 56, height: 56, child: Icon(e.value.icon, color: e.value.color, size: 38, semanticLabel: s.tr('sticker_${e.key}'))),
                ),
              ),
          ]),
        ]),
      ),
    );
    if (name == null) return;
    final (pageId, at) = _insertPoint();
    c.addObject(pageId, InkObject(id: newId(), type: 'sticker', x: at.dx - 28, y: at.dy - 28, w: 56, h: 56, props: {'sticker': name}));
    tools.select(EditorTool.lasso);
  }

  Future<void> _convertToText() async {
    final s = context.s;
    final sel = c.selection;
    if (sel == null) return;
    if (sv.recognition.readyLanguage(_langs) == null) {
      showMessage(context, sv.recognition.available ? s.tr('recognition_need_model') : s.tr('recognition_unavailable'));
      return;
    }
    final strokes = c.selectedStrokes();
    final text = await sv.recognition.recognize(strokes, _langs);
    if (!mounted) return;
    if (text == null || text.trim().isEmpty) {
      showMessage(context, s.tr('recognition_nothing'));
      return;
    }
    final b = sel.bounds;
    final lines = text.split('\n').length;
    final size = (b.height / lines / 1.4).clamp(10.0, 48.0);
    final obj = InkObject(id: newId(), type: 'text', x: b.left, y: b.top, w: math.max(80, b.width + 16), h: math.max(size * 1.6, b.height), props: {
      'runs': [
        {'text': text},
      ],
      'font': 'sans',
      'size': size.roundToDouble(),
      'color': strokes.isEmpty ? '#202124' : strokes.first.color,
    });
    c.deleteSelection();
    c.addObject(sel.pageId, obj);
  }

  Future<void> _export(String format) async {
    final s = context.s;
    showMessage(context, s.tr('exporting'));
    try {
      await c.flush();
      final pages = <InkPage>[];
      for (final id in c.pageIds) {
        final p = await sv.store.loadPage(id);
        if (p != null) pages.add(p);
      }
      final images = await PreloadedImages.load(pages, sv.store, sv.pdf);
      final name = safeFileName(c.notebook.title);
      try {
        switch (format) {
          case 'pdf':
            final bytes = await exportPdf(c.notebook, pages, images);
            await shareFiles([await writeExportFile('$name.pdf', bytes)], subject: c.notebook.title);
          case 'print':
            final bytes = await exportPdf(c.notebook, pages, images);
            await printPdf(name, bytes);
          case 'png':
            final page = pages[c.activeIndex.clamp(0, pages.length - 1)];
            final bytes = await renderPagePng(page, images, scale: 3);
            await shareFiles([await writeExportFile('$name-${c.activeIndex + 1}.png', bytes)], subject: c.notebook.title);
          case 'zip':
            final bytes = await exportZip(c.notebook, pages, sv.store, images);
            await shareFiles([await writeExportFile('$name.zip', bytes)], subject: c.notebook.title);
        }
      } finally {
        images.dispose();
      }
      if (mounted) ScaffoldMessenger.of(context).hideCurrentSnackBar();
    } catch (e) {
      if (mounted) showMessage(context, s.tr('export_failed'));
    }
  }

  Future<void> _present() async {
    await c.flush();
    if (!mounted) return;
    await Navigator.of(context).push(MaterialPageRoute<void>(fullscreenDialog: true, builder: (_) => PresentationScreen(controller: c)));
    tools.select(tools.lastInk);
  }

  // ---------------------------------------------------------------- audio
  Future<void> _record() async {
    final s = context.s;
    final a = sv.audio;
    if (a.state != RecorderState.idle) {
      await _stopRecording();
      return;
    }
    await a.closePlayer();
    final page = c.activePageId;
    if (page == null) return;
    final ok = await a.start(page);
    if (!ok && mounted) {
      showMessage(context, a.error == 'permission' ? s.tr('mic_permission') : s.tr('record_failed'));
    }
  }

  Future<void> _stopRecording() async {
    final a = sv.audio;
    final page = a.recordingPage;
    final marks = await a.stop();
    if (page != null) {
      await c.ensureLoaded(page);
      for (final m in marks) {
        c.addAudioMark(page, m);
      }
    }
    if (mounted && marks.isNotEmpty) showMessage(context, context.s.tr('recording_saved'));
  }

  Future<void> _recordings() async {
    final s = context.s;
    final id = c.activePageId;
    final scene = id == null ? null : await c.ensureLoaded(id);
    if (scene == null || !mounted) return;
    final recs = recordingsOf(scene.page);
    if (recs.isEmpty) {
      showMessage(context, s.tr('no_recordings'));
      return;
    }
    final r = await showModalBottomSheet<Recording>(
      context: context,
      builder: (ctx) => SafeArea(
        child: ListView(shrinkWrap: true, children: [
          SheetTitle(s.tr('recordings')),
          for (final r in recs)
            ListTile(
              contentPadding: const EdgeInsets.symmetric(horizontal: Space.xl),
              leading: const IconTile(icon: Icons.graphic_eq_rounded),
              title: Text(_timeOf(r.startedAt)),
              subtitle: Text(s.tr('segments', {'count': r.marks.length})),
              trailing: const Icon(Icons.play_arrow_rounded),
              onTap: () => Navigator.pop(ctx, r),
            ),
        ]),
      ),
    );
    if (r == null) return;
    await _play(id!, r);
  }

  String _timeOf(int epoch) {
    final t = DateTime.fromMillisecondsSinceEpoch(epoch);
    String two(int v) => v.toString().padLeft(2, '0');
    return '${t.day}.${t.month}.${t.year} ${two(t.hour)}:${two(t.minute)}';
  }

  Future<void> _play(String pageId, Recording r, {int? startEpoch}) async {
    final ok = await sv.audio.play(pageId, r, startEpoch: startEpoch, onSeekStroke: _seekStroke);
    if (!ok && mounted) showMessage(context, context.s.tr(sv.audio.error == 'missing' ? 'audio_missing' : 'playback_failed'));
  }

  void _seekStroke(InkStroke stroke) {
    final page = sv.audio.playingPage;
    final scene = page == null ? null : c.scene(page);
    if (scene == null) return;
    final recs = recordingsOf(scene.page);
    final r = recordingForStroke(recs, stroke, sv.audio.durations);
    if (r == null) {
      showMessage(context, context.s.tr('stroke_not_recorded'));
      return;
    }
    if (r.assetId == sv.audio.playing?.assetId) {
      sv.audio.seekToEpoch(stroke.ts);
    } else {
      _play(page!, r, startEpoch: stroke.ts);
    }
  }

  void _penAction(PenAction a) {
    if (a == PenAction.colorPalette) showToolOptions(context, tools);
  }

  // ------------------------------------------------------------------- UI
  void _openPages(BuildContext ctx, bool wide) {
    if (wide) {
      setState(() => _sidebar = !_sidebar);
    } else {
      Scaffold.of(ctx).openDrawer();
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = context.s;
    final width = MediaQuery.sizeOf(context).width;
    final wide = width >= Breakpoints.tablet;
    return ListenableBuilder(
      listenable: Listenable.merge([c, sv.settings, sv.audio]),
      builder: (context, _) {
        if (c.loadError != null) {
          return Scaffold(appBar: AppBar(), body: StatusView.error(strings: s, onRetry: c.load));
        }
        final floating = sv.settings.palettefloating && wide;
        return CallbackShortcuts(
          bindings: {
            const SingleActivator(LogicalKeyboardKey.keyZ, control: true): c.undo,
            const SingleActivator(LogicalKeyboardKey.keyZ, control: true, shift: true): c.redo,
            const SingleActivator(LogicalKeyboardKey.keyY, control: true): c.redo,
            const SingleActivator(LogicalKeyboardKey.delete): c.deleteSelection,
          },
          child: Focus(
            autofocus: true,
            child: Scaffold(
              backgroundColor: context.desk,
              appBar: _appBar(s, wide),
              body: AnimatedSwitcher(
                duration: Motion.medium,
                child: !c.loaded
                    ? const Center(key: ValueKey('loading'), child: InkLoader())
                    : SafeArea(
                        key: const ValueKey('loaded'),
                        top: false,
                        child: Row(
                          children: [
                            if (_sidebar && wide) PageSidebar(controller: c, onJump: (id) => canvas?.jumpToPage(id), onAction: _pageAction),
                            Expanded(child: _canvasArea(s, floating, wide)),
                          ],
                        ),
                      ),
              ),
              drawer: !wide && c.loaded
                  ? Drawer(
                      width: 216,
                      child: SafeArea(
                        child: PageSidebar(
                          controller: c,
                          width: 216,
                          onJump: (id) {
                            Navigator.pop(context);
                            canvas?.jumpToPage(id);
                          },
                          onAction: (id, a) {
                            Navigator.pop(context);
                            _pageAction(id, a);
                          },
                        ),
                      ),
                    )
                  : null,
            ),
          ),
        );
      },
    );
  }

  Widget _canvasArea(AppStrings s, bool floating, bool wide) {
    final audio = sv.audio;
    final recording = audio.state != RecorderState.idle;
    final playing = !recording && audio.playing != null;
    return Stack(
      children: [
        Positioned.fill(
          child: InkCanvas(
            key: _canvasKey,
            controller: c,
            settings: sv.settings,
            playback: audio.view,
            onPenAction: _penAction,
            onConvertToText: _convertToText,
            onViewportChanged: () => setState(() {}),
          ),
        ),
        // Page indicator and audio controls float at the top of the desk.
        Positioned(
          left: Space.md,
          right: Space.md,
          top: Space.md,
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            AnimatedSwitcher(
              duration: Motion.medium,
              transitionBuilder: (child, a) => FadeTransition(
                opacity: a,
                child: SizeTransition(sizeFactor: a, alignment: Alignment.topCenter, child: child),
              ),
              child: recording
                  ? Padding(
                      key: const ValueKey('rec'),
                      padding: const EdgeInsets.only(bottom: Space.sm),
                      child: _RecordBar(audio: audio, onStop: _stopRecording),
                    )
                  : playing
                  ? Padding(key: const ValueKey('play'), padding: const EdgeInsets.only(bottom: Space.sm), child: _PlayBar(audio: audio))
                  : const SizedBox(key: ValueKey('none'), width: double.infinity),
            ),
            Builder(builder: (ctx) => _PagePill(index: c.activeIndex, count: c.pageIds.length, onTap: () => _openPages(ctx, wide))),
          ]),
        ),
        if (floating)
          _floatingPalette()
        else
          Positioned(
            left: Space.md,
            right: Space.md,
            bottom: Space.md,
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 760),
                child: _PaletteShell(
                  child: SizedBox(
                    height: 60,
                    child: ToolPalette(tools: tools, settings: sv.settings, onInsertImage: _insertImage, onInsertSticker: _insertSticker),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }

  Widget _floatingPalette() {
    return LayoutBuilder(builder: (context, box) {
      final settings = sv.settings;
      final pos = _paletteDrag ?? settings.paletteOffset ?? Offset(box.maxWidth / 2 - 200, 12);
      // Vertical when docked near the left/right edge.
      final vertical = pos.dx < 24 || pos.dx > box.maxWidth - 90;
      final w = vertical ? 64.0 : math.min(box.maxWidth - 24, 640.0);
      final h = vertical ? math.min(box.maxHeight - 24, 620.0) : 64.0;
      final left = pos.dx.clamp(8.0, math.max(8.0, box.maxWidth - w - 8)).toDouble();
      final top = pos.dy.clamp(8.0, math.max(8.0, box.maxHeight - h - 8)).toDouble();
      final handle = GestureDetector(
        onPanUpdate: (d) => setState(() => _paletteDrag = Offset(left, top) + d.delta),
        onPanEnd: (_) {
          // Snap to the nearest edge.
          final p = _paletteDrag ?? Offset(left, top);
          final dl = p.dx, dr = box.maxWidth - p.dx - w, dt = p.dy, db = box.maxHeight - p.dy - h;
          final m = [dl, dr, dt, db].reduce(math.min);
          final snapped = m == dl
              ? Offset(8, p.dy)
              : m == dr
              ? Offset(box.maxWidth - 72, p.dy)
              : m == dt
              ? Offset(p.dx, 8)
              : Offset(p.dx, box.maxHeight - 72);
          settings.update((s) => s.paletteOffset = snapped);
          setState(() => _paletteDrag = null);
        },
        child: Tooltip(
          message: context.s.tr('move_palette'),
          child: SizedBox(
            width: vertical ? 48 : 36,
            height: vertical ? 36 : 48,
            child: Icon(Icons.drag_indicator_rounded, color: Theme.of(context).colorScheme.onSurfaceVariant),
          ),
        ),
      );
      return AnimatedPositioned(
        duration: _paletteDrag == null ? Motion.medium : Duration.zero,
        curve: Motion.curve,
        left: left,
        top: top,
        width: w,
        height: h,
        child: _PaletteShell(
          child: ToolPalette(
            tools: tools,
            settings: sv.settings,
            vertical: vertical,
            onInsertImage: _insertImage,
            onInsertSticker: _insertSticker,
            dragHandle: handle,
          ),
        ),
      );
    });
  }

  PreferredSizeWidget _appBar(AppStrings s, bool wide) {
    final recording = sv.audio.state != RecorderState.idle;
    final cs = Theme.of(context).colorScheme;
    final title = c.notebook.title.isEmpty ? s.tr('untitled') : c.notebook.title;
    Widget chip = SizedBox(width: 22, height: 30, child: NotebookCover(color: coverColorOf(c.notebook.cover), compact: true, elevated: false));
    if (!widget.embedded) chip = Hero(tag: 'cover-${c.notebook.id}', child: chip);
    return AppBar(
      backgroundColor: context.desk,
      automaticallyImplyLeading: false,
      leading: widget.embedded
          ? (wide ? null : IconButton(tooltip: s.tr('back'), icon: const Icon(Icons.arrow_back_rounded), onPressed: widget.onClose))
          : IconButton(tooltip: s.tr('back'), icon: const Icon(Icons.arrow_back_rounded), onPressed: () => Navigator.maybePop(context)),
      titleSpacing: widget.embedded && wide ? Space.lg : 0,
      title: Tooltip(
        message: s.tr('rename'),
        child: InkWell(
          onTap: _rename,
          borderRadius: BorderRadius.circular(Radii.sm),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: Space.sm, horizontal: Space.xs),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              chip,
              const SizedBox(width: Space.md),
              Flexible(
                child: Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: NoemtTheme.serif(Theme.of(context).textTheme.titleLarge).copyWith(fontSize: 19, color: cs.onSurface),
                ),
              ),
            ]),
          ),
        ),
      ),
      actions: [
        if (wide)
          IconButton(
            tooltip: s.tr('pages'),
            icon: Icon(_sidebar ? Icons.view_sidebar_rounded : Icons.view_sidebar_outlined),
            onPressed: () => setState(() => _sidebar = !_sidebar),
          ),
        _UndoRedo(controller: c),
        if (wide || recording)
          IconButton(
            tooltip: recording ? s.tr('stop_recording') : s.tr('record'),
            icon: Icon(recording ? Icons.stop_circle_rounded : Icons.mic_none_rounded, color: recording ? cs.error : null),
            onPressed: _record,
          ),
        if (wide) IconButton(tooltip: s.tr('add_page'), icon: const Icon(Icons.note_add_outlined), onPressed: () async => _jumpSoon(await c.addPage())),
        if (wide) const SyncStatusButton(),
        Builder(
          builder: (ctx) => PopupMenuButton<String>(
            tooltip: s.tr('more'),
            icon: const Icon(Icons.more_vert_rounded),
            onSelected: (v) => v == 'pages' ? Scaffold.of(ctx).openDrawer() : _menu(v),
            itemBuilder: (_) => [
              if (!wide) _item('pages', Icons.view_sidebar_outlined, s.tr('pages')),
              if (!wide) _item('add_page', Icons.note_add_outlined, s.tr('add_page')),
              if (!wide && !recording) _item('record', Icons.mic_none_rounded, s.tr('record')),
              _item('paper', Icons.grid_on_rounded, s.tr('paper')),
              _item('recordings', Icons.graphic_eq_rounded, s.tr('recordings')),
              _item('present', Icons.slideshow_rounded, s.tr('present')),
              const PopupMenuDivider(),
              _item('select_all', Icons.select_all_rounded, s.tr('select_all')),
              _item('paste', Icons.content_paste_rounded, s.tr('paste')),
              _item('tape_show', Icons.visibility_outlined, s.tr('tape_reveal_all')),
              _item('tape_hide', Icons.visibility_off_outlined, s.tr('tape_hide_all')),
              _item('fit', Icons.fit_screen_rounded, s.tr('fit_width')),
              if (wide)
                _item(
                  'float',
                  sv.settings.palettefloating ? Icons.dock_rounded : Icons.picture_in_picture_alt_rounded,
                  sv.settings.palettefloating ? s.tr('dock_palette') : s.tr('float_palette'),
                ),
              const PopupMenuDivider(),
              _item('pdf', Icons.picture_as_pdf_outlined, s.tr('export_pdf')),
              _item('png', Icons.image_outlined, s.tr('export_png')),
              _item('zip', Icons.folder_zip_outlined, s.tr('export_zip')),
              _item('print', Icons.print_outlined, s.tr('print')),
            ],
          ),
        ),
        const SizedBox(width: Space.xs),
      ],
    );
  }

  PopupMenuItem<String> _item(String v, IconData icon, String label) =>
      PopupMenuItem(value: v, child: ListTile(contentPadding: EdgeInsets.zero, leading: Icon(icon), title: Text(label)));

  Future<void> _menu(String v) async {
    final page = c.activePageId;
    switch (v) {
      case 'add_page':
        _jumpSoon(await c.addPage());
      case 'paper':
        await _paper();
      case 'record':
        await _record();
      case 'recordings':
        await _recordings();
      case 'present':
        await _present();
      case 'select_all':
        if (page != null) {
          tools.select(EditorTool.lasso);
          c.selectAll(page);
        }
      case 'paste':
        final (pid, at) = _insertPoint();
        if (!await c.paste(pid, at) && mounted) showMessage(context, context.s.tr('clipboard_empty'));
        tools.select(EditorTool.lasso);
      case 'tape_show':
        if (page != null) c.setAllTape(page, false);
      case 'tape_hide':
        if (page != null) c.setAllTape(page, true);
      case 'fit':
        canvas?.fitWidth();
      case 'float':
        sv.settings.update((s) => s.palettefloating = !s.palettefloating);
      case 'pdf':
      case 'png':
      case 'zip':
      case 'print':
        await _export(v);
    }
  }
}

/// Rounded floating surface for the tool palette.
class _PaletteShell extends StatelessWidget {
  const _PaletteShell({required this.child});
  final Widget child;
  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(Radii.lg + 2),
        boxShadow: context.palette.lift(1.3),
      ),
      child: Material(
        color: cs.surface,
        borderRadius: BorderRadius.circular(Radii.lg + 2),
        clipBehavior: Clip.antiAlias,
        child: child,
      ),
    );
  }
}

/// Undo and redo joined in one pill.
class _UndoRedo extends StatelessWidget {
  const _UndoRedo({required this.controller});
  final EditorController controller;
  @override
  Widget build(BuildContext context) {
    final s = context.s;
    final cs = Theme.of(context).colorScheme;
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: Space.xs),
      decoration: BoxDecoration(color: cs.surface.withValues(alpha: 0.7), borderRadius: BorderRadius.circular(Radii.lg)),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        IconButton(tooltip: s.tr('undo'), icon: const Icon(Icons.undo_rounded), onPressed: controller.canUndo ? controller.undo : null),
        IconButton(tooltip: s.tr('redo'), icon: const Icon(Icons.redo_rounded), onPressed: controller.canRedo ? controller.redo : null),
      ]),
    );
  }
}

/// "2 / 5" tag at the top of the desk; opens the page overview.
class _PagePill extends StatelessWidget {
  const _PagePill({required this.index, required this.count, required this.onTap});
  final int index, count;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) {
    final s = context.s;
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    return Semantics(
      button: true,
      label: '${s.tr('pages')}: ${s.tr('page_n', {'page': index + 1})} / $count',
      excludeSemantics: true,
      child: DecoratedBox(
        decoration: BoxDecoration(borderRadius: BorderRadius.circular(Radii.lg), boxShadow: context.palette.lift(0.5)),
        child: Material(
          color: cs.surface.withValues(alpha: 0.94),
          borderRadius: BorderRadius.circular(Radii.lg),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(Space.md, 6, Space.sm, 6),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                Icon(Icons.auto_stories_outlined, size: 16, color: cs.primary),
                const SizedBox(width: 6),
                Text(
                  '${index + 1} / $count',
                  style: theme.textTheme.labelLarge?.copyWith(fontFeatures: const [ui.FontFeature.tabularFigures()]),
                ),
                Icon(Icons.expand_more_rounded, size: 18, color: cs.onSurfaceVariant),
              ]),
            ),
          ),
        ),
      ),
    );
  }
}

/// Floating pill used by the recorder and the player.
class _AudioPill extends StatelessWidget {
  const _AudioPill({required this.children});
  final List<Widget> children;
  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 560),
      child: DecoratedBox(
        decoration: BoxDecoration(borderRadius: BorderRadius.circular(Radii.xl), boxShadow: context.palette.lift(1.2)),
        child: Material(
          color: cs.surface,
          borderRadius: BorderRadius.circular(Radii.xl),
          clipBehavior: Clip.antiAlias,
          child: SizedBox(height: 56, child: Row(children: children)),
        ),
      ),
    );
  }
}

class _RecordBar extends StatelessWidget {
  const _RecordBar({required this.audio, required this.onStop});
  final AudioController audio;
  final VoidCallback onStop;
  @override
  Widget build(BuildContext context) {
    final s = context.s;
    final cs = Theme.of(context).colorScheme;
    final paused = audio.state == RecorderState.paused;
    String fmt(Duration d) => '${d.inMinutes.toString().padLeft(2, '0')}:${(d.inSeconds % 60).toString().padLeft(2, '0')}';
    return _AudioPill(children: [
      const SizedBox(width: Space.lg),
      _RecDot(active: !paused),
      const SizedBox(width: Space.md),
      Expanded(
        child: Semantics(
          liveRegion: true,
          child: Text(
            '${paused ? s.tr('recording_paused') : s.tr('recording')} · ${fmt(audio.elapsed)}',
            style: Theme.of(context).textTheme.titleSmall?.copyWith(fontFeatures: const [ui.FontFeature.tabularFigures()]),
            overflow: TextOverflow.ellipsis,
          ),
        ),
      ),
      IconButton(
        tooltip: paused ? s.tr('resume') : s.tr('pause'),
        icon: Icon(paused ? Icons.play_arrow_rounded : Icons.pause_rounded),
        onPressed: paused ? audio.resume : audio.pause,
      ),
      IconButton.filledTonal(
        tooltip: s.tr('stop_recording'),
        style: IconButton.styleFrom(backgroundColor: cs.errorContainer, foregroundColor: cs.onErrorContainer),
        icon: const Icon(Icons.stop_rounded),
        onPressed: onStop,
      ),
      const SizedBox(width: Space.xs),
    ]);
  }
}

/// Recording indicator that breathes while recording.
class _RecDot extends StatefulWidget {
  const _RecDot({required this.active});
  final bool active;
  @override
  State<_RecDot> createState() => _RecDotState();
}

class _RecDotState extends State<_RecDot> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 900));

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync();
  }

  @override
  void didUpdateWidget(_RecDot old) {
    super.didUpdateWidget(old);
    _sync();
  }

  void _sync() {
    if (widget.active && !MediaQuery.of(context).disableAnimations) {
      if (!_c.isAnimating) _c.repeat(reverse: true);
    } else {
      _c.stop();
      _c.value = 1;
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return FadeTransition(
      opacity: Tween(begin: 0.35, end: 1.0).animate(_c),
      child: Container(
        width: 12,
        height: 12,
        decoration: BoxDecoration(color: widget.active ? cs.error : cs.onSurfaceVariant, shape: BoxShape.circle),
      ),
    );
  }
}

class _PlayBar extends StatelessWidget {
  const _PlayBar({required this.audio});
  final AudioController audio;
  @override
  Widget build(BuildContext context) {
    final s = context.s;
    final tt = Theme.of(context).textTheme;
    final total = audio.duration.inMilliseconds.toDouble();
    final pos = audio.position.inMilliseconds.toDouble().clamp(0.0, math.max(1.0, total.toDouble())).toDouble();
    String fmt(Duration d) => '${d.inMinutes.toString().padLeft(2, '0')}:${(d.inSeconds % 60).toString().padLeft(2, '0')}';
    const tab = [ui.FontFeature.tabularFigures()];
    return _AudioPill(children: [
      const SizedBox(width: Space.xs),
      IconButton.filled(
        tooltip: audio.isPlaying ? s.tr('pause') : s.tr('play'),
        icon: Icon(audio.isPlaying ? Icons.pause_rounded : Icons.play_arrow_rounded),
        onPressed: audio.togglePlay,
      ),
      const SizedBox(width: Space.xs),
      Text(fmt(audio.position), style: tt.labelMedium?.copyWith(fontFeatures: tab)),
      Expanded(
        child: Slider(
          value: pos,
          max: math.max(1.0, total.toDouble()),
          onChanged: (v) => audio.seek(Duration(milliseconds: v.round())),
          semanticFormatterCallback: (v) => fmt(Duration(milliseconds: v.round())),
        ),
      ),
      Text(fmt(audio.duration), style: tt.labelMedium?.copyWith(fontFeatures: tab)),
      PopupMenuButton<double>(
        tooltip: s.tr('speed'),
        initialValue: audio.speed,
        onSelected: audio.setSpeed,
        itemBuilder: (_) => [for (final v in const [0.75, 1.0, 1.25, 1.5, 2.0]) PopupMenuItem(value: v, child: Text('${v}x'))],
        child: SizedBox(width: 52, height: 48, child: Center(child: Text('${audio.speed}x', style: tt.labelLarge?.copyWith(fontWeight: FontWeight.w700)))),
      ),
      IconButton(tooltip: s.tr('close_player'), icon: const Icon(Icons.close_rounded), onPressed: audio.closePlayer),
    ]);
  }
}
