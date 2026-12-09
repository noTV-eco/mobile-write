import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:noemt_write/ink/geometry.dart';
import 'package:noemt_write/ink/history.dart';
import 'package:noemt_write/ink/model.dart';
import 'package:noemt_write/ink/shapes.dart';
import 'package:noemt_write/ink/spatial_index.dart';
import 'package:noemt_write/ink/stroke_geometry.dart';

InkStroke line(String id, Offset a, Offset b, {int n = 20, double w = 4, String tool = 'pen'}) => InkStroke(
  id: id,
  tool: tool,
  color: '#202124',
  alpha: 1,
  width: w,
  points: [for (var i = 0; i <= n; i++) InkPoint.input(a.dx + (b.dx - a.dx) * i / n, a.dy + (b.dy - a.dy) * i / n, .5, 0, i == 0 ? 0 : 8)],
  ts: 1000,
);

List<Offset> jitter(List<Offset> pts, double amount, [int seed = 1]) {
  final r = math.Random(seed);
  return [for (final p in pts) p + Offset((r.nextDouble() - .5) * amount, (r.nextDouble() - .5) * amount)];
}

List<Offset> densify(List<Offset> poly, double step) {
  final out = <Offset>[poly.first];
  for (var i = 1; i < poly.length; i++) {
    final n = math.max(1, ((poly[i] - poly[i - 1]).distance / step).ceil());
    for (var k = 1; k <= n; k++) {
      out.add(Offset.lerp(poly[i - 1], poly[i], k / n)!);
    }
  }
  return out;
}

void main() {
  group('smoothing and width model', () {
    final pts = [for (var i = 0; i < 40; i++) InkPoint.input(i * 3.0, math.sin(i / 4) * 20 + (i.isEven ? .8 : -.8), .3 + i / 80, .2, 8)];
    final s = InkStroke(id: 'a', tool: 'pen', color: '#000000', alpha: 1, width: 4, points: pts, ts: 0);

    test('is deterministic', () {
      final a = strokeSamples(s), b = strokeSamples(s);
      expect(a.length, b.length);
      for (var i = 0; i < a.length; i++) {
        expect([a[i].x, a[i].y, a[i].radius], [b[i].x, b[i].y, b[i].radius]);
      }
    });

    test('removes jitter but keeps end points', () {
      final sm = smoothPositions(pts);
      expect(sm.first, pts.first.offset);
      expect(sm.last, pts.last.offset);
      double roughness(List<Offset> p) {
        var r = 0.0;
        for (var i = 1; i < p.length - 1; i++) {
          r += ((p[i - 1] + p[i + 1]) / 2 - p[i]).distance;
        }
        return r;
      }
      expect(roughness(sm), lessThan(roughness(pts.map((p) => p.offset).toList()) * 0.5));
    });

    test('samples are evenly spaced', () {
      final ss = strokeSamples(s, spacing: 1.5);
      for (var i = 1; i < ss.length; i++) {
        expect((ss[i].offset - ss[i - 1].offset).distance, lessThan(3.2));
      }
    });

    test('pen width grows with pressure and thins with speed', () {
      List<InkPoint> run(double p, int dt) => [for (var i = 0; i < 10; i++) InkPoint.input(i * 5.0, 0, p, 0, dt)];
      double meanR(List<InkPoint> p) {
        final ss = samplesFor(p, 4, ToolProfile.pen);
        return ss.map((s) => s.radius).reduce((a, b) => a + b) / ss.length;
      }
      expect(meanR(run(.9, 16)), greaterThan(meanR(run(.2, 16))));
      expect(meanR(run(.5, 2)), lessThan(meanR(run(.5, 40))));
    });

    test('highlighter is constant width and multiplies', () {
      final ss = samplesFor([for (var i = 0; i < 10; i++) InkPoint.input(i * 5.0, 0, i / 10, 0, 8)], 10, ToolProfile.highlighter);
      expect(ss.map((s) => s.radius).toSet().length, 1);
      expect(ToolProfile.highlighter.blend, BlendMode.multiply);
    });

    test('brush is direction sensitive', () {
      double r(Offset dir) => samplesFor([for (var i = 0; i < 10; i++) InkPoint.input(dir.dx * i * 5, dir.dy * i * 5, .6, 0, 16)], 6, ToolProfile.brush)[5].radius;
      expect(r(const Offset(1, 1)), lessThan(r(const Offset(1, -1))));
    });

    test('outline polygon encloses the centre line', () {
      final poly = outlinePolygon(strokeSamples(s));
      expect(polygonContains(poly, strokeSamples(s)[10].offset), isTrue);
      expect(polygonContains(poly, const Offset(-50, -50)), isFalse);
    });

    test('prediction extrapolates along velocity', () {
      final p = predictPoints([for (var i = 0; i < 5; i++) InkPoint(i * 2.0, 0, .5, 0, 8)]);
      expect(p, isNotEmpty);
      expect(p.last.x, greaterThan(8));
    });
  });

  group('hit testing', () {
    final s = line('s', Offset.zero, const Offset(100, 0));
    test('segment interior and distance', () {
      expect(strokeHits(s, const Offset(50, 5), 4), isTrue);
      expect(strokeHits(s, const Offset(50, 7), 4), isFalse);
      expect(strokeHits(s, const Offset(150, 0), 4), isFalse);
    });
    test('fast eraser sweep catches strokes between samples', () {
      expect(strokeHitsSweep(s, const Offset(50, -40), const Offset(50, 40), 2), isTrue);
      expect(strokeHitsSweep(s, const Offset(150, -40), const Offset(150, 40), 2), isFalse);
    });
    test('lasso selects strokes mostly inside', () {
      final poly = rectPolygon(const Rect.fromLTRB(-10, -10, 70, 10));
      expect(lassoSelectsStroke(poly, s), isTrue, reason: '70% inside');
      expect(lassoSelectsStroke(rectPolygon(const Rect.fromLTRB(-10, -10, 30, 10)), s), isFalse);
    });
    test('rotated object hit test', () {
      final o = InkObject(id: 'o', type: 'sticker', x: 0, y: 0, w: 100, h: 10, rot: math.pi / 2);
      expect(objectHits(o, const Offset(50, 40)), isTrue);
      expect(objectHits(o, const Offset(5, 5)), isFalse);
    });
  });

  group('pixel eraser', () {
    test('splits a stroke in two and keeps timing', () {
      final s = line('s', Offset.zero, const Offset(100, 0));
      var n = 0;
      final pieces = eraseFromStroke(s, const Offset(50, -20), const Offset(50, 20), 5, () => 'p${n++}')!;
      expect(pieces, hasLength(2));
      expect(pieces[0].bounds.right, lessThan(50));
      expect(pieces[1].bounds.left, greaterThan(44));
      expect(pieces[1].ts, greaterThan(s.ts));
      expect(pieces.map((p) => p.id), ['p0', 'p1']);
    });
    test('untouched stroke returns null, fully covered returns empty', () {
      final s = line('s', Offset.zero, const Offset(10, 0), n: 2);
      expect(eraseFromStroke(s, const Offset(50, 50), const Offset(60, 60), 3, () => 'x'), isNull);
      expect(eraseFromStroke(s, const Offset(-5, 0), const Offset(15, 0), 10, () => 'x'), isEmpty);
    });
  });

  group('transforms', () {
    test('rotate + scale about a point', () {
      final m = Affine.rotateAbout(Offset.zero, math.pi / 2).multiply(Affine.scaleAbout(Offset.zero, 2, 2));
      final p = m.apply(const Offset(1, 0));
      expect(p.dx, closeTo(0, 1e-9));
      expect(p.dy, closeTo(2, 1e-9));
      expect(m.scale, closeTo(2, 1e-9));
      expect(m.rotation, closeTo(math.pi / 2, 1e-9));
    });
    test('stroke width scales with transform', () {
      final s = transformStroke(line('s', Offset.zero, const Offset(10, 0)), Affine.scaleAbout(Offset.zero, 3, 3));
      expect(s.width, 12);
      expect(s.points.last.x, 30);
      expect(s.id, 's');
    });
  });

  group('shape recognition', () {
    test('line', () {
      final r = recognizeShape(jitter(densify([Offset.zero, const Offset(200, 40)], 4), 2))!;
      expect(r.kind, 'line');
    });
    test('rectangle snaps axis-aligned', () {
      final pts = jitter(densify([Offset.zero, const Offset(200, 3), const Offset(198, 120), const Offset(2, 118), const Offset(1, 4)], 4), 3);
      final r = recognizeShape(pts)!;
      expect(r.kind, 'rect');
      expect(r.points[0].dy, closeTo(r.points[1].dy, 1e-6));
    });
    test('ellipse', () {
      final pts = jitter([for (var i = 0; i <= 64; i++) Offset(100 + 80 * math.cos(i / 64 * 2 * math.pi), 100 + 50 * math.sin(i / 64 * 2 * math.pi))], 3);
      expect(recognizeShape(pts)!.kind, 'ellipse');
    });
    test('triangle becomes a polygon', () {
      final pts = jitter(densify([Offset.zero, const Offset(200, 0), const Offset(100, 170), const Offset(2, 3)], 4), 2);
      final r = recognizeShape(pts)!;
      expect(r.kind, 'poly');
      expect(r.points.length, 4);
    });
    test('arrow', () {
      final pts = densify([Offset.zero, const Offset(200, 0), const Offset(180, -18)], 3);
      final r = recognizeShape(pts)!;
      expect(r.kind, 'arrow');
      expect(r.points[1], const Offset(200, 0));
    });
    test('scribble is not a shape', () {
      final r = math.Random(3);
      final pts = [for (var i = 0; i < 80; i++) Offset(r.nextDouble() * 200, r.nextDouble() * 200)];
      expect(recognizeShape(pts), isNull);
    });
    test('shape points and straightedge projection', () {
      final pts = shapeToPoints([Offset.zero, const Offset(40, 0)]);
      expect(pts.length, 11);
      final p = projectOntoLine(const Offset(10, 5), Offset.zero, 0);
      expect(p, const Offset(10, 0));
    });
  });

  group('spatial index', () {
    test('query returns only overlapping items', () {
      final idx = SpatialIndex<String>(cellSize: 50);
      idx.insert('a', const Rect.fromLTWH(0, 0, 10, 10));
      idx.insert('b', const Rect.fromLTWH(500, 500, 10, 10));
      idx.insert('c', const Rect.fromLTWH(-300, 0, 1000, 5));
      expect(idx.query(const Rect.fromLTWH(0, 0, 20, 20)), {'a', 'c'});
      idx.remove('c');
      expect(idx.query(const Rect.fromLTWH(0, 0, 20, 20)), {'a'});
      idx.insert('a', const Rect.fromLTWH(1000, 1000, 1, 1));
      expect(idx.query(const Rect.fromLTWH(0, 0, 20, 20)), isEmpty);
      expect(idx.length, 2);
    });
  });

  group('undo / redo', () {
    InkPage page() => InkPage(id: 'p', notebookId: 'n');
    test('add, undo, redo, redo cleared by new edit', () {
      final p = page(), h = PageHistory();
      final a = line('a', Offset.zero, const Offset(10, 0)), b = line('b', Offset.zero, const Offset(0, 10));
      h.apply(p, PageEdit(addedStrokes: [a]));
      h.apply(p, PageEdit(addedStrokes: [b]));
      expect(p.strokes.map((s) => s.id), ['a', 'b']);
      expect(h.undo(p), isTrue);
      expect(p.strokes.map((s) => s.id), ['a']);
      expect(h.redo(p), isTrue);
      expect(p.strokes.map((s) => s.id), ['a', 'b']);
      h.undo(p);
      h.apply(p, PageEdit(addedStrokes: [line('c', Offset.zero, const Offset(5, 5))]));
      expect(h.canRedo, isFalse);
    });
    test('removal undo restores z-order', () {
      final p = page(), h = PageHistory();
      final s = [for (final id in ['a', 'b', 'c']) line(id, Offset.zero, const Offset(10, 0))];
      for (final x in s) {
        h.apply(p, PageEdit(addedStrokes: [x]));
      }
      h.apply(p, PageEdit(removedStrokes: [s[1]]));
      expect(p.strokes.map((s) => s.id), ['a', 'c']);
      h.undo(p);
      expect(p.strokes.map((s) => s.id), ['a', 'b', 'c']);
    });
    test('move replaces in place and groups count as one step', () {
      final p = page(), h = PageHistory();
      final a = line('a', Offset.zero, const Offset(10, 0)), b = line('b', Offset.zero, const Offset(10, 0));
      h.apply(p, PageEdit(addedStrokes: [a, b]));
      final moved = transformStroke(a, Affine.translate(5, 5));
      h.beginGroup();
      h.apply(p, PageEdit(removedStrokes: [a], addedStrokes: [moved]));
      h.apply(p, PageEdit(removedStrokes: [b]));
      h.endGroup();
      expect(p.strokes.single.points.first.x, 5);
      expect(h.undoDepth, 2);
      h.undo(p);
      expect(p.strokes.map((s) => s.id), ['a', 'b']);
      expect(p.strokes.first.points.first.x, 0);
    });
    test('paper changes are undoable', () {
      final p = page(), h = PageHistory();
      h.apply(p, PageEdit(paperBefore: p.paper.copy(), paperAfter: Paper(template: 'grid')));
      expect(p.template, 'grid');
      h.undo(p);
      expect(p.template, 'blank');
    });
    test('history depth is capped', () {
      final p = page(), h = PageHistory(limit: 3);
      for (var i = 0; i < 10; i++) {
        h.apply(p, PageEdit(addedStrokes: [line('$i', Offset.zero, const Offset(1, 1))]));
      }
      expect(h.undoDepth, 3);
    });
  });
}
