// Shape recognition for "hold to snap": the user draws roughly and keeps the
// pen still; the stroke becomes a clean line, rectangle, ellipse, arrow or
// polygon. Pure geometry, deterministic, unit-tested.
import 'dart:math' as math;
import 'dart:ui';

import 'geometry.dart';
import 'model.dart';

class RecognizedShape {
  const RecognizedShape(this.kind, this.points);

  /// One of [inkShapes].
  final String kind;

  /// Clean outline as a polyline (closed shapes repeat the first point).
  final List<Offset> points;
}

double _angleAt(Offset a, Offset b, Offset c) {
  final v1 = a - b, v2 = c - b;
  final l = v1.distance * v2.distance;
  if (l == 0) return math.pi;
  return math.acos(((v1.dx * v2.dx + v1.dy * v2.dy) / l).clamp(-1.0, 1.0));
}

RecognizedShape? recognizeShape(List<Offset> raw) {
  if (raw.length < 2) return null;
  final length = pathLength(raw);
  if (length < 12) return null;
  final bounds = raw.skip(1).fold(Rect.fromPoints(raw.first, raw.first), (r, p) => r.expandToInclude(Rect.fromPoints(p, p)));
  final diag = math.max(1.0, math.sqrt(bounds.width * bounds.width + bounds.height * bounds.height));
  final chord = (raw.last - raw.first).distance;
  final closed = chord < math.max(0.18 * length, 8) && length > 2.2 * chord;

  if (!closed) {
    if (chord / length > 0.94) return RecognizedShape('line', [raw.first, raw.last]);
    final simple = simplify(raw, diag * 0.06);
    // Arrow: one long shaft followed by a short head wing (or two) that turns
    // back sharply at the shaft's end.
    if (simple.length >= 3 && simple.length <= 5) {
      final shaft = (simple[1] - simple[0]).distance;
      final rest = pathLength(simple.sublist(1));
      final turn = math.pi - _angleAt(simple[0], simple[1], simple[2]);
      if (shaft > 0.55 * (shaft + rest) && rest < shaft * 0.8 && turn > math.pi * 0.55) {
        return RecognizedShape('arrow', arrowPoints(simple[0], simple[1]));
      }
    }
    return null;
  }

  final closedPts = [...raw, raw.first];
  final simple = simplify(closedPts, diag * 0.07);
  // Remove the duplicated closing vertex and merge near-collinear corners.
  final corners = <Offset>[...simple.sublist(0, simple.length - 1)];
  var changed = true;
  while (changed && corners.length > 3) {
    changed = false;
    for (var i = 0; i < corners.length; i++) {
      final a = corners[(i - 1 + corners.length) % corners.length], b = corners[i], c = corners[(i + 1) % corners.length];
      if (_angleAt(a, b, c) > math.pi * 0.82 || (b - a).distance < diag * 0.08) {
        corners.removeAt(i);
        changed = true;
        break;
      }
    }
  }

  // Ellipse test: radial deviation from the fitted axis-aligned ellipse.
  final c = bounds.center;
  final rx = math.max(bounds.width / 2, 1.0), ry = math.max(bounds.height / 2, 1.0);
  var dev = 0.0;
  for (final p in raw) {
    final nx = (p.dx - c.dx) / rx, ny = (p.dy - c.dy) / ry;
    dev += (math.sqrt(nx * nx + ny * ny) - 1).abs();
  }
  dev /= raw.length;
  final roundish = dev < 0.12;

  if (corners.length == 4 && !roundish) {
    final angles = [for (var i = 0; i < 4; i++) _angleAt(corners[(i + 3) % 4], corners[i], corners[(i + 1) % 4])];
    if (angles.every((a) => (a - math.pi / 2).abs() < 0.35)) {
      return RecognizedShape('rect', _rectFrom(corners));
    }
  }
  if (roundish && corners.length > 4) return RecognizedShape('ellipse', ellipsePoints(bounds));
  if (corners.length >= 3 && corners.length <= 8 && !roundish) {
    return RecognizedShape('poly', [...corners, corners.first]);
  }
  if (roundish) return RecognizedShape('ellipse', ellipsePoints(bounds));
  return null;
}

/// Rectangle through four rough corners: keeps the dominant edge angle,
/// snapping to axis-aligned when within 8 degrees.
List<Offset> _rectFrom(List<Offset> q) {
  var angle = math.atan2(q[1].dy - q[0].dy, q[1].dx - q[0].dx);
  final snapped = (angle / (math.pi / 2)).roundToDouble() * (math.pi / 2);
  if ((angle - snapped).abs() < 0.14) angle = snapped;
  final center = Offset(q.map((p) => p.dx).reduce((a, b) => a + b) / 4, q.map((p) => p.dy).reduce((a, b) => a + b) / 4);
  // Measure extents in the rotated frame.
  var minU = double.infinity, maxU = -double.infinity, minV = double.infinity, maxV = -double.infinity;
  for (final p in q) {
    final r = rotatePoint(p, center, -angle);
    minU = math.min(minU, r.dx);
    maxU = math.max(maxU, r.dx);
    minV = math.min(minV, r.dy);
    maxV = math.max(maxV, r.dy);
  }
  final corners = [Offset(minU, minV), Offset(maxU, minV), Offset(maxU, maxV), Offset(minU, maxV)]
      .map((p) => rotatePoint(p, center, angle))
      .toList();
  return [...corners, corners.first];
}

List<Offset> ellipsePoints(Rect r, {int segments = 48}) => [
  for (var i = 0; i <= segments; i++)
    Offset(r.center.dx + r.width / 2 * math.cos(2 * math.pi * i / segments), r.center.dy + r.height / 2 * math.sin(2 * math.pi * i / segments)),
];

List<Offset> arrowPoints(Offset from, Offset to) {
  final d = to - from;
  final len = d.distance;
  final head = math.min(24.0, len * 0.3);
  final ang = math.atan2(d.dy, d.dx);
  final w1 = to - Offset(math.cos(ang - 0.45), math.sin(ang - 0.45)) * head;
  final w2 = to - Offset(math.cos(ang + 0.45), math.sin(ang + 0.45)) * head;
  return [from, to, w1, to, w2];
}

/// Polyline -> stroke points spaced <= 4 units with constant pressure so the
/// clean shape still renders with the tool's look.
List<InkPoint> shapeToPoints(List<Offset> poly, {double pressure = 0.5, int firstDt = 0}) {
  final out = <InkPoint>[];
  for (var i = 0; i < poly.length; i++) {
    if (i == 0) {
      out.add(InkPoint.input(poly[0].dx, poly[0].dy, pressure, 0, firstDt));
      continue;
    }
    final a = poly[i - 1], b = poly[i];
    final n = math.max(1, ((b - a).distance / 4).ceil());
    for (var k = 1; k <= n; k++) {
      final p = Offset.lerp(a, b, k / n)!;
      out.add(InkPoint.input(p.dx, p.dy, pressure, 0, 1));
    }
  }
  return out;
}

/// Projects [p] onto the straightedge line through [origin] with [angle].
Offset projectOntoLine(Offset p, Offset origin, double angle) {
  final dir = Offset(math.cos(angle), math.sin(angle));
  final t = (p - origin).dx * dir.dx + (p - origin).dy * dir.dy;
  return origin + dir * t;
}
