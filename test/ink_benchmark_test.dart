import 'dart:math' as math;
import 'dart:ui' as ui;
import 'dart:ui' show Rect, Offset;

import 'package:flutter_test/flutter_test.dart';
import 'package:noemt_write/ink/model.dart';
import 'package:noemt_write/ink/render.dart';

InkPage densePage(int count, {int seed = 7}) {
  final r = math.Random(seed);
  final strokes = <InkStroke>[];
  for (var i = 0; i < count; i++) {
    final x = r.nextDouble() * 560 + 10, y = r.nextDouble() * 800 + 20;
    final pts = <InkPoint>[];
    var px = x, py = y;
    for (var k = 0; k < 18; k++) {
      px += r.nextDouble() * 3;
      py += (r.nextDouble() - .5) * 3;
      pts.add(InkPoint.input(px, py, .3 + r.nextDouble() * .6, 0, k == 0 ? 0 : 8));
    }
    strokes.add(InkStroke(id: 's$i', tool: i % 7 == 0 ? 'highlighter' : 'pen', color: '#202124', alpha: i % 7 == 0 ? .4 : 1, width: 2.5, points: pts, ts: i));
  }
  return InkPage(id: 'bench', notebookId: 'n', strokes: strokes, paper: Paper(template: 'lined'));
}

/// One frame: page-space canvas at [pxPerUnit], visible rect in page units.
int frame(TileCache cache, PageScene scene, Rect visible, double pxPerUnit, {int budget = 8}) {
  final sw = Stopwatch()..start();
  final rec = ui.PictureRecorder();
  final c = ui.Canvas(rec);
  c.scale(pxPerUnit);
  cache.rasterBudget = budget;
  cache.needsMoreFrames = false;
  cache.paint(c, scene, visible, pxPerUnit, NoImages());
  rec.endRecording().dispose();
  return sw.elapsedMicroseconds;
}

void main() {
  test('10k strokes: culling and tile cache keep cached frames cheap', () {
    final build = Stopwatch()..start();
    final page = densePage(10000);
    final scene = PageScene(page);
    final buildMs = build.elapsedMilliseconds;
    // Phone viewport: ~400x700 logical px at 3x, zoomed to 2x -> 6 px per unit.
    const pxPerUnit = 6.0;
    var visible = const Rect.fromLTWH(100, 100, 400 / 2, 700 / 2);

    // Culling: only strokes near the viewport are candidates.
    final candidates = scene.strokesIn(visible).length;
    expect(candidates, lessThan(page.strokes.length * 0.25));

    final cache = TileCache();
    // Warm-up: rasterise all visible tiles over a few frames.
    var warm = 0;
    do {
      frame(cache, scene, visible, pxPerUnit);
      warm++;
    } while (cache.needsMoreFrames && warm < 50);
    expect(cache.needsMoreFrames, isFalse);
    final tiles = cache.length;

    // Cached frames: pan a little each frame inside the cached area.
    cache.stats.reset();
    final times = <int>[];
    for (var i = 0; i < 60; i++) {
      times.add(frame(cache, scene, visible.shift(Offset(0, (i % 5) * 2.0)), pxPerUnit, budget: 0));
    }
    times.sort();
    final median = times[times.length ~/ 2];
    expect(cache.stats.strokesPainted, 0, reason: 'cached frames blit tiles only');
    expect(cache.stats.rasterised, 0);
    // Generous bound for a shared CI box; typical result is well under 1 ms.
    expect(median, lessThan(8000), reason: 'median cached frame ${median}us');

    // Committing a stroke invalidates only the tiles it touches.
    final s = InkStroke(id: 'new', tool: 'pen', color: '#FF0000', alpha: 1, width: 3, points: [InkPoint.input(150, 150, .5, 0, 0), InkPoint.input(160, 152, .5, 0, 8)], ts: 1);
    page.strokes.add(s);
    scene.sync(added: [s]);
    cache.stats.reset();
    frame(cache, scene, visible, pxPerUnit, budget: 100);
    expect(cache.stats.rasterised, inInclusiveRange(1, 4));
    expect(cache.length, tiles);

    // Zooming in: missing tiles fall back to scaled coarser tiles, never to
    // painting all strokes.
    cache.stats.reset();
    visible = const Rect.fromLTWH(120, 120, 100, 175);
    frame(cache, scene, visible, 12, budget: 0);
    expect(cache.stats.fallbackScaled, greaterThan(0));
    expect(cache.stats.strokesPainted, 0);

    // ignore: avoid_print
    print('10k strokes: index ${buildMs}ms, warm-up $warm frames/$tiles tiles, cached frame median ${median}us');
  });

  test('vector fallback only paints strokes inside the missing tile', () {
    final page = densePage(10000, seed: 3);
    final scene = PageScene(page);
    final cache = TileCache();
    frame(cache, scene, const Rect.fromLTWH(0, 0, 64, 64), 4, budget: 0);
    expect(cache.stats.fallbackVector, greaterThan(0));
    expect(cache.stats.strokesPainted, lessThan(1500));
  });

  test('LRU cache stays bounded', () {
    final scene = PageScene(densePage(500));
    final cache = TileCache(maxTiles: 20);
    for (var y = 0.0; y < 800; y += 100) {
      frame(cache, scene, Rect.fromLTWH(0, y, 595, 100), 4, budget: 1000);
    }
    expect(cache.length, lessThanOrEqualTo(20));
  });
}
