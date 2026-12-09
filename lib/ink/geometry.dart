// Hit-testing, lasso selection, affine transforms and the pixel eraser.
import 'dart:math' as math;
import 'dart:ui';

import 'model.dart';

double distanceToSegment(Offset p, Offset a, Offset b) {
  final d = b - a;
  final len2 = d.dx * d.dx + d.dy * d.dy;
  if (len2 == 0) return (p - a).distance;
  final t = (((p.dx - a.dx) * d.dx + (p.dy - a.dy) * d.dy) / len2).clamp(0.0, 1.0);
  return (p - (a + d * t)).distance;
}

/// Minimum distance between segments ab and cd.
double segmentDistance(Offset a, Offset b, Offset c, Offset d) {
  if (_segmentsIntersect(a, b, c, d)) return 0;
  return [
    distanceToSegment(a, c, d),
    distanceToSegment(b, c, d),
    distanceToSegment(c, a, b),
    distanceToSegment(d, a, b),
  ].reduce(math.min);
}

double _cross(Offset o, Offset a, Offset b) => (a.dx - o.dx) * (b.dy - o.dy) - (a.dy - o.dy) * (b.dx - o.dx);

bool _segmentsIntersect(Offset a, Offset b, Offset c, Offset d) {
  final d1 = _cross(c, d, a), d2 = _cross(c, d, b), d3 = _cross(a, b, c), d4 = _cross(a, b, d);
  return ((d1 > 0 && d2 < 0) || (d1 < 0 && d2 > 0)) && ((d3 > 0 && d4 < 0) || (d3 < 0 && d4 > 0));
}

/// True when [point] is within [radius] of the stroke's centre line plus half
/// its width. Works for single-point strokes (dots).
bool strokeHits(InkStroke stroke, Offset point, double radius) {
  final ps = stroke.points;
  if (ps.isEmpty || !stroke.bounds.inflate(radius).contains(point)) return false;
  final reach = radius + stroke.width / 2;
  if (ps.length == 1) return (ps.first.offset - point).distance <= reach;
  for (var i = 1; i < ps.length; i++) {
    if (distanceToSegment(point, ps[i - 1].offset, ps[i].offset) <= reach) return true;
  }
  return false;
}

/// True when the eraser swept from [from] to [to] touches the stroke.
bool strokeHitsSweep(InkStroke stroke, Offset from, Offset to, double radius) {
  final ps = stroke.points;
  final sweep = Rect.fromPoints(from, to).inflate(radius);
  if (ps.isEmpty || !stroke.bounds.overlaps(sweep)) return false;
  final reach = radius + stroke.width / 2;
  if (ps.length == 1) return distanceToSegment(ps.first.offset, from, to) <= reach;
  for (var i = 1; i < ps.length; i++) {
    if (segmentDistance(ps[i - 1].offset, ps[i].offset, from, to) <= reach) return true;
  }
  return false;
}

bool objectHits(InkObject o, Offset point, [double slop = 0]) {
  final local = rotatePoint(point, o.center, -o.rot);
  return o.rect.inflate(slop).contains(local);
}

Offset rotatePoint(Offset p, Offset c, double angle) {
  if (angle == 0) return p;
  final cs = math.cos(angle), sn = math.sin(angle);
  final d = p - c;
  return c + Offset(d.dx * cs - d.dy * sn, d.dx * sn + d.dy * cs);
}

/// Even-odd ray casting.
bool polygonContains(List<Offset> poly, Offset p) {
  var inside = false;
  for (var i = 0, j = poly.length - 1; i < poly.length; j = i++) {
    final a = poly[i], b = poly[j];
    if ((a.dy > p.dy) != (b.dy > p.dy) && p.dx < (b.dx - a.dx) * (p.dy - a.dy) / (b.dy - a.dy) + a.dx) {
      inside = !inside;
    }
  }
  return inside;
}

/// A stroke is lassoed when at least [fraction] of its points are inside.
bool lassoSelectsStroke(List<Offset> poly, InkStroke s, {double fraction = 0.6}) {
  if (poly.length < 3 || s.points.isEmpty) return false;
  var inside = 0;
  for (final p in s.points) {
    if (polygonContains(poly, p.offset)) inside++;
  }
  return inside >= math.max(1, (s.points.length * fraction).ceil());
}

bool lassoSelectsObject(List<Offset> poly, InkObject o) => poly.length >= 3 && polygonContains(poly, o.center);

List<Offset> rectPolygon(Rect r) => [r.topLeft, r.topRight, r.bottomRight, r.bottomLeft];

/// 2D affine transform: x' = a*x + c*y + tx, y' = b*x + d*y + ty.
class Affine {
  const Affine(this.a, this.b, this.c, this.d, this.tx, this.ty);
  final double a, b, c, d, tx, ty;

  static const identity = Affine(1, 0, 0, 1, 0, 0);
  factory Affine.translate(double x, double y) => Affine(1, 0, 0, 1, x, y);
  factory Affine.scaleAbout(Offset o, double sx, double sy) => Affine(sx, 0, 0, sy, o.dx * (1 - sx), o.dy * (1 - sy));
  factory Affine.rotateAbout(Offset o, double angle) {
    final cs = math.cos(angle), sn = math.sin(angle);
    return Affine(cs, sn, -sn, cs, o.dx - cs * o.dx + sn * o.dy, o.dy - sn * o.dx - cs * o.dy);
  }

  /// this after [other] (apply other first).
  Affine multiply(Affine o) => Affine(
    a * o.a + c * o.b,
    b * o.a + d * o.b,
    a * o.c + c * o.d,
    b * o.c + d * o.d,
    a * o.tx + c * o.ty + tx,
    b * o.tx + d * o.ty + ty,
  );

  Offset apply(Offset p) => Offset(a * p.dx + c * p.dy + tx, b * p.dx + d * p.dy + ty);
  double get scale => math.sqrt((a * d - b * c).abs());
  double get rotation => math.atan2(b, a);
  bool get isIdentity => a == 1 && b == 0 && c == 0 && d == 1 && tx == 0 && ty == 0;
}

InkStroke transformStroke(InkStroke s, Affine m, {String? newId}) => s.copyWith(
  id: newId,
  points: [
    for (final p in s.points)
      () {
        final q = m.apply(p.offset);
        return p.moved(q.dx, q.dy);
      }(),
  ],
  width: (s.width * m.scale).clamp(0.1, 400.0),
);

InkObject transformObject(InkObject o, Affine m, {String? newId}) {
  final c = m.apply(o.center);
  final s = m.scale;
  final w = o.w * s, h = o.h * s;
  final props = Map<String, dynamic>.of(o.props);
  if (o.type == 'text' && props['size'] is num) props['size'] = ((props['size'] as num) * s).clamp(4, 400);
  return o.copyWith(id: newId, x: c.dx - w / 2, y: c.dy - h / 2, w: w, h: h, rot: o.rot + m.rotation, props: props);
}

/// Splits [stroke] where the eraser circle (centre on the segment from..to,
/// [radius]) covers it. Returns null when untouched, otherwise the remaining
/// pieces (possibly empty). Timing is preserved: each piece starts at its
/// original offset so audio sync still lines up.
List<InkStroke>? eraseFromStroke(InkStroke stroke, Offset from, Offset to, double radius, String Function() idGen) {
  if (!strokeHitsSweep(stroke, from, to, radius)) return null;
  final reach = radius + stroke.width * 0.25;
  // Densify long segments so the cut is accurate to ~radius/3.
  final step = math.max(0.5, radius / 3);
  final pts = <InkPoint>[];
  for (var i = 0; i < stroke.points.length; i++) {
    final p = stroke.points[i];
    if (i > 0) {
      final prev = stroke.points[i - 1];
      final len = (p.offset - prev.offset).distance;
      final n = (len / step).floor();
      for (var k = 1; k < n; k++) {
        final t = k / n;
        pts.add(InkPoint(
          prev.x + (p.x - prev.x) * t,
          prev.y + (p.y - prev.y) * t,
          prev.pressure + (p.pressure - prev.pressure) * t,
          prev.tilt + (p.tilt - prev.tilt) * t,
          0,
        ));
      }
      pts.add(p);
    } else {
      pts.add(p);
    }
  }
  // Absolute time for each densified point (interpolated points carry 0 dt).
  final times = <int>[];
  var t = 0;
  for (final p in pts) {
    t += p.dt;
    times.add(t);
  }
  final firstOffset = stroke.points.first.dt;
  final pieces = <InkStroke>[];
  var run = <int>[];
  void flush() {
    if (run.isEmpty) return;
    final startT = times[run.first];
    final piecePts = <InkPoint>[];
    for (var k = 0; k < run.length; k++) {
      final p = pts[run[k]];
      final dt = k == 0 ? startT : times[run[k]] - times[run[k - 1]];
      piecePts.add(InkPoint.input(p.x, p.y, p.pressure, p.tilt, dt).withDt(dt));
    }
    final relStart = startT - firstOffset;
    pieces.add(stroke.copyWith(id: idGen(), points: piecePts, ts: stroke.ts + relStart, clearShape: true));
    run = [];
  }

  for (var i = 0; i < pts.length; i++) {
    if (distanceToSegment(pts[i].offset, from, to) <= reach) {
      flush();
    } else {
      run.add(i);
    }
  }
  flush();
  // Drop tiny crumbs left at the edge of the eraser.
  pieces.removeWhere((s) => s.points.length < 2 && stroke.points.length > 1);
  return pieces;
}

/// Ramer-Douglas-Peucker simplification.
List<Offset> simplify(List<Offset> pts, double epsilon) {
  if (pts.length < 3) return List.of(pts);
  var maxD = 0.0, idx = 0;
  for (var i = 1; i < pts.length - 1; i++) {
    final d = distanceToSegment(pts[i], pts.first, pts.last);
    if (d > maxD) {
      maxD = d;
      idx = i;
    }
  }
  if (maxD <= epsilon) return [pts.first, pts.last];
  final left = simplify(pts.sublist(0, idx + 1), epsilon);
  final right = simplify(pts.sublist(idx), epsilon);
  return [...left.sublist(0, left.length - 1), ...right];
}

double pathLength(List<Offset> pts) {
  var l = 0.0;
  for (var i = 1; i < pts.length; i++) {
    l += (pts[i] - pts[i - 1]).distance;
  }
  return l;
}
