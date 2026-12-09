// Onboarding sample notebook: a real notebook (normal Ink v1 pages) that shows
// what the tools do. Created once on first launch, deletable like any other.
import 'dart:math' as math;
import 'dart:ui' show Offset;

import '../ink/model.dart';
import '../l10n/app_strings.dart';
import 'library.dart';
import 'notebook.dart';

/// Builds handwriting-like points for a wave between [x0] and [x1].
List<InkPoint> _wave(double x0, double x1, double y, {double amp = 6, double freq = 0.09}) {
  final pts = <InkPoint>[];
  var dt = 0;
  for (var x = x0; x <= x1; x += 3) {
    final p = 0.35 + 0.4 * math.sin((x - x0) / (x1 - x0) * math.pi);
    pts.add(InkPoint.input(x, y + amp * math.sin(x * freq), p, 0.2, dt));
    dt = 8;
  }
  return pts;
}

List<InkPoint> _line(Offset a, Offset b) {
  final n = math.max(2, ((b - a).distance / 4).ceil());
  return [
    for (var i = 0; i <= n; i++) InkPoint.input(a.dx + (b.dx - a.dx) * i / n, a.dy + (b.dy - a.dy) * i / n, 0.5, 0, i == 0 ? 0 : 8),
  ];
}

InkStroke _stroke(String tool, String color, double width, List<InkPoint> pts, int ts, {double alpha = 1, String? shape}) =>
    InkStroke(id: newId(), tool: tool, color: color, alpha: alpha, width: width, points: pts, ts: ts, shape: shape);

/// Creates the sample notebook in the user's language and returns it.
Future<Notebook> createSampleNotebook(Library library, AppStrings s) async {
  final nb = await library.createNotebook(title: s.tr('sample_title'), template: 'lined', cover: '#24427A');
  final store = library.store;
  final page = (await store.loadPage(nb.pageOrder.first))!;
  final ts = DateTime.now().millisecondsSinceEpoch;
  page.objects.addAll([
    InkObject(id: newId(), type: 'text', x: 60, y: 60, w: 470, h: 40, props: {'text': s.tr('sample_heading'), 'size': 26, 'color': '#202124'}),
    InkObject(id: newId(), type: 'text', x: 60, y: 120, w: 470, h: 120, props: {'text': s.tr('sample_body'), 'size': 15, 'color': '#5B6170'}),
    InkObject(id: newId(), type: 'sticker', x: 470, y: 300, w: 64, h: 64, props: {'sticker': 'star'}),
    InkObject(id: newId(), type: 'tape', x: 60, y: 640, w: 300, h: 34, props: {'hidden': true}),
    InkObject(id: newId(), type: 'text', x: 60, y: 600, w: 470, h: 30, props: {'text': s.tr('sample_tape'), 'size': 14, 'color': '#5B6170'}),
  ]);
  page.strokes.addAll([
    _stroke('pen', '#202124', 2.5, _wave(60, 360, 300), ts),
    _stroke('pen', '#3157C8', 2.5, _wave(60, 300, 340, amp: 4, freq: 0.14), ts + 1500),
    _stroke('highlighter', '#F2E94E', 14, _line(const Offset(56, 300), const Offset(370, 300)), ts + 3000, alpha: 0.35),
    _stroke('marker', '#D43C52', 4, _line(const Offset(60, 420), const Offset(240, 420)), ts + 4500, shape: 'line'),
    _stroke('brush', '#17966A', 6, _wave(60, 400, 500, amp: 12, freq: 0.05), ts + 6000),
  ]);
  page.recognizedText = s.tr('sample_heading');
  await store.savePage(page);
  return nb;
}
