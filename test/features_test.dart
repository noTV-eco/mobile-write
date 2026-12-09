import 'dart:convert';
import 'dart:ui';

import 'package:archive/archive.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noemt_write/audio/audio_sync.dart';
import 'package:noemt_write/data/library.dart';
import 'package:noemt_write/data/local_store.dart';
import 'package:noemt_write/data/settings.dart';
import 'package:noemt_write/editor/editor_controller.dart';
import 'package:noemt_write/editor/tools.dart';
import 'package:noemt_write/export/exporter.dart';
import 'package:noemt_write/ink/geometry.dart';
import 'package:noemt_write/ink/model.dart';
import 'package:noemt_write/ink/render.dart';
import 'package:noemt_write/recognition/recognizer.dart';

import 'support/test_services.dart';

InkStroke stroke(String id, double x, double y, {int ts = 0, String color = '#202124'}) => InkStroke(
  id: id,
  tool: 'pen',
  color: color,
  alpha: 1,
  width: 2,
  points: [for (var i = 0; i < 6; i++) InkPoint(x + i * 4, y + i, 0.5, 0, i == 0 ? 0 : 8)],
  ts: ts,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late LocalStore store;
  late Library library;

  setUp(() async {
    store = await openTestStore();
    library = Library(store);
  });

  group('library', () {
    test('trash, restore, empty trash and purge after 30 days', () async {
      final a = await library.createNotebook(title: 'A');
      final b = await library.createNotebook(title: 'B');
      await library.trash(a);
      expect((await store.notebook(a.id))!.trashed, isTrue);
      await library.restore((await store.notebook(a.id))!);
      expect((await store.notebook(a.id))!.trashed, isFalse);
      await library.trash((await store.notebook(b.id))!);
      await library.emptyTrash();
      expect(await store.notebook(b.id), isNull);
      expect(await store.loadPage(b.pageOrder.first), isNull);
      final old = (await store.notebook(a.id))!..trashedAt = DateTime.now().toUtc().subtract(const Duration(days: 31)).toIso8601String();
      await store.saveNotebook(old);
      expect(await library.purgeOldTrash(), 1);
      expect(await store.notebook(a.id), isNull);
    });

    test('duplicate copies pages with new ids; page ops keep pageOrder right', () async {
      final nb = await library.createNotebook(title: 'Src');
      final p0 = (await store.loadPage(nb.pageOrder.first))!..strokes.add(stroke('s', 10, 10));
      await store.savePage(p0);
      final p1 = await library.addPage(nb);
      final dup = await library.duplicatePage(nb, p0.id);
      expect(nb.pageOrder, [p0.id, dup!.id, p1.id]);
      expect(dup.strokes.single.id, 's');
      await library.reorderPages(nb, [p1.id, p0.id, dup.id]);
      await library.deletePage(nb, dup.id);
      expect((await store.notebook(nb.id))!.pageOrder, [p1.id, p0.id]);
      final copy = await library.duplicateNotebook((await store.notebook(nb.id))!, titleSuffix: '(copy)');
      expect(copy.title, 'Src (copy)');
      expect(copy.pageOrder, hasLength(2));
      expect(copy.pageOrder.toSet().intersection({p0.id, p1.id}), isEmpty);
      final other = await library.createNotebook(title: 'Other');
      await library.movePageTo((await store.notebook(nb.id))!, p0.id, other);
      expect((await store.notebook(other.id))!.pageOrder, contains(p0.id));
      expect((await store.notebook(nb.id))!.pageOrder, isNot(contains(p0.id)));
      expect((await store.loadPage(p0.id))!.notebookId, other.id);
    });

    test('search covers titles, tags, recognized handwriting and PDF text', () async {
      final nb = await library.createNotebook(title: 'Biology');
      nb.tags = ['cells'];
      await store.saveNotebook(nb);
      final other = await library.createNotebook(title: 'History');
      final p = (await store.loadPage(other.pageOrder.first))!..recognizedText = 'The French Revolution began in 1789';
      await store.savePage(p);
      final pdfNb = await library.createNotebook(title: 'Paper');
      await store.savePage((await store.loadPage(pdfNb.pageOrder.first))!, pdfText: 'photosynthesis in leaves');
      expect((await store.search('biol')).keys, [nb.id]);
      expect((await store.search('cells')).keys, [nb.id]);
      expect((await store.search('revolution'))[other.id], contains('Revolution'));
      expect((await store.search('photosynthesis')).keys, [pdfNb.id]);
      expect(await store.search('50%_'), isEmpty);
    });

    test('reorder persists the manual sort order', () async {
      final a = await library.createNotebook(title: 'A');
      final b = await library.createNotebook(title: 'B');
      await library.reorder([a, b]);
      final all = await store.notebooks()
        ..sort((x, y) => x.sortIndex!.compareTo(y.sortIndex!));
      expect(all.map((n) => n.title), ['A', 'B']);
    });
  });

  group('editor controller', () {
    late EditorController c;
    late String pid;

    setUp(() async {
      final nb = await library.createNotebook(title: 'Edit');
      pid = nb.pageOrder.first;
      c = EditorController(store: store, library: library, notebook: nb, tools: ToolState(Settings.memory()));
      await c.load();
      await c.ensureLoaded(pid);
    });

    tearDown(() => c.dispose());

    InkPage page() => c.scene(pid)!.page;

    test('lasso selection: recolor, duplicate, delete, undo', () async {
      c.addStroke(pid, stroke('a', 100, 100));
      c.addStroke(pid, stroke('b', 400, 400));
      c.selectLasso(pid, const [Offset(80, 80), Offset(160, 80), Offset(160, 140), Offset(80, 140)]);
      expect(c.selectedStrokes().map((s) => s.id), ['a']);
      c.recolorSelection('#D43C52');
      expect(page().strokes.firstWhere((s) => s.id == 'a').color, '#D43C52');
      c.duplicateSelection();
      expect(page().strokes, hasLength(3));
      c.deleteSelection();
      expect(page().strokes, hasLength(2));
      c.undo();
      expect(page().strokes, hasLength(3));
      c.undo();
      c.undo();
      expect(page().strokes.firstWhere((s) => s.id == 'a').color, '#202124');
      await c.flush();
      expect((await store.loadPage(pid))!.strokes.map((s) => s.id).toSet(), {'a', 'b'});
    });

    test('copy and paste through the system clipboard', () async {
      String? clip;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'Clipboard.setData') clip = (call.arguments as Map)['text'] as String?;
        if (call.method == 'Clipboard.getData') return {'text': clip};
        return null;
      });
      c.addStroke(pid, stroke('a', 100, 100));
      c.selectAll(pid);
      await c.copySelection();
      expect(clip, contains(InkClipboard.mime));
      InkClipboard.strokes = [];
      expect(await c.paste(pid, const Offset(300, 300)), isTrue);
      expect(page().strokes, hasLength(2));
      final pasted = page().strokes.last;
      expect(pasted.id, isNot('a'));
      expect(pasted.bounds.center.dx, closeTo(300, 1));
    });

    test('tape hides and reveals; transform moves the selection', () async {
      final tape = InkObject(id: 't', type: 'tape', x: 10, y: 10, w: 100, h: 20, props: {'hidden': true});
      c.addObject(pid, tape, select: false);
      c.toggleTape(pid, page().objects.single);
      expect(page().objects.single.hidden, isFalse);
      c.setAllTape(pid, true);
      expect(page().objects.single.hidden, isTrue);
      c.addStroke(pid, stroke('m', 100, 100));
      c.selectLasso(pid, const [Offset(80, 80), Offset(160, 80), Offset(160, 140), Offset(80, 140)]);
      final before = page().strokes.single.bounds;
      c.beginTransform();
      c.updateTransform(Affine.translate(50, 0));
      c.commitTransform();
      expect(page().strokes.single.bounds.left, closeTo(before.left + 50, 0.5));
    });

    test('recognized text and audio marks are stored on the page', () async {
      c.setRecognizedText(pid, 'hello');
      c.addAudioMark(pid, AudioMark(assetId: 'a' * 64, startedAt: 1000));
      await c.flush();
      final p = (await store.loadPage(pid))!;
      expect(p.recognizedText, 'hello');
      expect(p.audioMarks.single.startedAt, 1000);
    });
  });

  group('audio sync', () {
    final page = InkPage(id: 'p', notebookId: 'n', audioMarks: [
      const AudioMark(assetId: 'x', startedAt: 10000, offsetMs: 0),
      // paused 5 s after 2 s of audio, resumed at 17000
      const AudioMark(assetId: 'x', startedAt: 17000, offsetMs: 2000),
    ]);

    test('maps wall clock to playback position across pauses', () {
      final r = recordingsOf(page).single;
      expect(positionAt(r, 11000), 1000);
      expect(positionAt(r, 13000), isNull, reason: 'recording was paused');
      expect(positionAt(r, 18000), 3000);
      expect(epochAt(r, 3000), 18000);
      expect(positionAt(r, 9000), isNull);
    });

    test('finds the recording that was running when a stroke was written', () {
      final recs = recordingsOf(page);
      expect(recordingForStroke(recs, stroke('s', 0, 0, ts: 17500), {'x': 5000}), isNotNull);
      expect(recordingForStroke(recs, stroke('s', 0, 0, ts: 30000), {'x': 5000}), isNull);
    });
  });

  group('recognition', () {
    test('needs a downloaded model, then recognises line by line', () async {
      final engine = FakeRecognizer();
      final svc = RecognitionService(engine);
      await svc.refresh();
      expect(svc.readyLanguage(['de', 'en']), isNull);
      expect(await svc.recognize([stroke('a', 0, 0)], ['de']), isNull);
      expect(await svc.download('en'), isTrue);
      expect(svc.readyLanguage(['de', 'en']), 'en');
      final text = await svc.recognize([stroke('a', 0, 0), stroke('b', 0, 200)], ['de', 'en']);
      expect(text, 'hello\nhello');
    });

    test('a missing platform plugin marks recognition unavailable', () async {
      final svc = RecognitionService(_NoPlugin());
      await svc.refresh();
      expect(svc.available, isFalse);
      expect(svc.states.values.toSet(), {ModelState.unavailable});
    });

    test('strokes are grouped into lines top to bottom, left to right', () {
      final lines = groupLines([stroke('r', 200, 10), stroke('l', 10, 12), stroke('d', 10, 120)]);
      expect([for (final l in lines) l.map((s) => s.id).join()], ['lr', 'd']);
    });
  });

  group('export', () {
    InkPage sample() => InkPage(
      id: 'p1',
      notebookId: 'n',
      strokes: [stroke('a', 50, 50), stroke('b', 100, 300, color: '#3157C8')],
      objects: [InkObject(id: 'o', type: 'text', x: 40, y: 500, w: 300, h: 30, props: {'text': 'Grüße'})],
    );

    test('annotated PDF has one vector page per notebook page', () async {
      final nb = await library.createNotebook(title: 'Export');
      final bytes = await exportPdf(nb, [sample(), sample()], NoImages());
      final text = latin1.decode(bytes);
      expect(text.startsWith('%PDF'), isTrue);
      expect(RegExp(r'/Type\s*/Page\b').allMatches(text).length, 2);
    });

    test('PNG and ZIP exports', () async {
      final png = await renderPagePng(sample(), NoImages(), scale: 1);
      expect(png.sublist(1, 4), utf8.encode('PNG'));
      final nb = await library.createNotebook(title: 'Zip');
      final zip = await exportZip(nb, [sample()], store, NoImages());
      final names = ZipDecoder().decodeBytes(zip).files.map((f) => f.name).toSet();
      expect(names, containsAll(['notebook.json', 'pages/001-p1.json', 'pages/001.png', 'README.txt']));
      expect(safeFileName('a/b:c?'), isNot(contains('/')));
    });
  });
}

class _NoPlugin implements InkRecognizer {
  @override
  Future<bool> isDownloaded(String lang) => throw MissingPluginException();
  @override
  Future<bool> download(String lang) => throw MissingPluginException();
  @override
  Future<bool> delete(String lang) => throw MissingPluginException();
  @override
  Future<String?> recognize(List<InkStroke> strokes, String lang, {String preContext = ''}) => throw MissingPluginException();
}
