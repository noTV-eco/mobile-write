// Deterministic stroke geometry: smoothing, resampling and the width model.
// The same input points always give the same samples, so the web renderer can
// reproduce what the tablet showed (documented in docs/INK_RENDERING.md).
import 'dart:math' as math;
import 'dart:ui';

import 'model.dart';

class StrokeSample {
  const StrokeSample(this.x, this.y, this.radius);
  final double x, y, radius;
  Offset get offset => Offset(x, y);
}

/// Tool-specific rendering parameters.
class ToolProfile {
  const ToolProfile({
    required this.minFactor,
    required this.pressureGain,
    required this.pressureExp,
    required this.velocityThinning,
    this.nib = 0,
    this.blend = BlendMode.srcOver,
    this.defaultAlpha = 1,
    this.pressureAlpha = 0,
  });

  final double minFactor, pressureGain, pressureExp, velocityThinning;

  /// 0 = round nib; >0 = calligraphic flat nib strength (brush).
  final double nib;
  final BlendMode blend;
  final double defaultAlpha;

  /// How strongly the mean pressure lowers opacity (pencil).
  final double pressureAlpha;

  static const pen = ToolProfile(minFactor: 0.4, pressureGain: 1.2, pressureExp: 1, velocityThinning: 0.3);
  static const pencil = ToolProfile(
    minFactor: 0.55,
    pressureGain: 0.8,
    pressureExp: 1,
    velocityThinning: 0.1,
    defaultAlpha: 0.85,
    pressureAlpha: 0.45,
  );
  static const marker = ToolProfile(minFactor: 0.9, pressureGain: 0.2, pressureExp: 1, velocityThinning: 0);
  static const highlighter = ToolProfile(
    minFactor: 1,
    pressureGain: 0,
    pressureExp: 1,
    velocityThinning: 0,
    blend: BlendMode.multiply,
    defaultAlpha: 0.4,
  );
  static const brush = ToolProfile(minFactor: 0.2, pressureGain: 1.6, pressureExp: 1.3, velocityThinning: 0.45, nib: 0.65);

  static ToolProfile of(String tool) => switch (tool) {
    'pencil' => pencil,
    'marker' => marker,
    'highlighter' => highlighter,
    'brush' => brush,
    _ => pen,
  };

  /// Opacity actually painted for a stroke of this tool.
  double paintAlpha(InkStroke s) {
    if (pressureAlpha == 0 || s.points.isEmpty) return s.alpha;
    var sum = 0.0;
    for (final p in s.points) {
      sum += p.pressure;
    }
    final mean = sum / s.points.length;
    return (s.alpha * (1 - pressureAlpha + pressureAlpha * mean)).clamp(0.05, 1.0);
  }
}

/// Smooth with a [1,2,1]/4 kernel, keeping the end points fixed. Two passes
/// remove digitiser jitter without visibly rounding corners.
List<Offset> smoothPositions(List<InkPoint> pts, {int passes = 2}) {
  var cur = [for (final p in pts) p.offset];
  if (cur.length < 3) return cur;
  for (var pass = 0; pass < passes; pass++) {
    final next = List<Offset>.filled(cur.length, Offset.zero);
    next[0] = cur[0];
    next[cur.length - 1] = cur[cur.length - 1];
    for (var i = 1; i < cur.length - 1; i++) {
      next[i] = Offset(
        (cur[i - 1].dx + 2 * cur[i].dx + cur[i + 1].dx) / 4,
        (cur[i - 1].dy + 2 * cur[i].dy + cur[i + 1].dy) / 4,
      );
    }
    cur = next;
  }
  return cur;
}

/// Velocity (units per ms) at each input point, exponentially smoothed.
List<double> velocities(List<InkPoint> pts) {
  final out = List<double>.filled(pts.length, 0);
  var v = 0.0;
  for (var i = 1; i < pts.length; i++) {
    final d = (pts[i].offset - pts[i - 1].offset).distance;
    final dt = math.max(pts[i].dt, 4); // digitisers report >= 4 ms apart
    v = v * 0.6 + (d / dt) * 0.4;
    out[i] = v;
  }
  if (pts.length > 1) out[0] = out[1];
  return out;
}

double _widthFactor(ToolProfile prof, double pressure, double velocity, double direction) {
  final p = pressure.clamp(0.0, 1.0);
  var f = prof.minFactor + prof.pressureGain * math.pow(p, prof.pressureExp);
  if (prof.velocityThinning > 0) {
    f *= 1 - prof.velocityThinning * math.min(velocity / 4, 1);
  }
  if (prof.nib > 0) {
    // Flat nib held at 45 degrees: thin when moving along the nib.
    f *= (1 - prof.nib) + prof.nib * math.sin(direction - math.pi / 4).abs();
  }
  return f;
}

/// Converts input points to evenly spaced samples (<= [spacing] units apart)
/// along a Catmull-Rom spline through the smoothed points, each with a radius.
List<StrokeSample> strokeSamples(InkStroke s, {double spacing = 1.5}) =>
    samplesFor(s.points, s.width, ToolProfile.of(s.tool), spacing: spacing);

List<StrokeSample> samplesFor(List<InkPoint> pts, double width, ToolProfile prof, {double spacing = 1.5}) {
  if (pts.isEmpty) return const [];
  final pos = smoothPositions(pts);
  final vel = velocities(pts);
  if (pts.length == 1) {
    return [StrokeSample(pos[0].dx, pos[0].dy, width * _widthFactor(prof, pts[0].pressure, 0, math.pi / 2) / 2)];
  }
  // Direction per point (central difference).
  double dir(int i) {
    final a = pos[math.max(0, i - 1)], b = pos[math.min(pos.length - 1, i + 1)];
    return math.atan2(b.dy - a.dy, b.dx - a.dx);
  }

  final radii = [for (var i = 0; i < pts.length; i++) width * _widthFactor(prof, pts[i].pressure, vel[i], dir(i)) / 2];
  // Smooth radii so width changes are gradual.
  for (var i = 1; i < radii.length; i++) {
    radii[i] = radii[i - 1] * 0.35 + radii[i] * 0.65;
  }
  final out = <StrokeSample>[StrokeSample(pos[0].dx, pos[0].dy, radii[0])];
  for (var i = 0; i < pos.length - 1; i++) {
    final p0 = pos[math.max(0, i - 1)], p1 = pos[i], p2 = pos[i + 1], p3 = pos[math.min(pos.length - 1, i + 2)];
    final len = (p2 - p1).distance;
    final steps = math.max(1, (len / spacing).ceil());
    for (var k = 1; k <= steps; k++) {
      final t = k / steps;
      final t2 = t * t, t3 = t2 * t;
      final x = 0.5 *
          ((2 * p1.dx) + (-p0.dx + p2.dx) * t + (2 * p0.dx - 5 * p1.dx + 4 * p2.dx - p3.dx) * t2 +
              (-p0.dx + 3 * p1.dx - 3 * p2.dx + p3.dx) * t3);
      final y = 0.5 *
          ((2 * p1.dy) + (-p0.dy + p2.dy) * t + (2 * p0.dy - 5 * p1.dy + 4 * p2.dy - p3.dy) * t2 +
              (-p0.dy + 3 * p1.dy - 3 * p2.dy + p3.dy) * t3);
      out.add(StrokeSample(x, y, radii[i] + (radii[i + 1] - radii[i]) * t));
    }
  }
  return out;
}

void _addQuad(Path path, Offset a, Offset b, Offset c, Offset d) {
  // Orient every sub-path counter-clockwise so the non-zero fill is a union.
  final area = (b.dx - a.dx) * (c.dy - a.dy) - (c.dx - a.dx) * (b.dy - a.dy) +
      (c.dx - a.dx) * (d.dy - a.dy) - (d.dx - a.dx) * (c.dy - a.dy);
  if (area >= 0) {
    path
      ..moveTo(a.dx, a.dy)
      ..lineTo(b.dx, b.dy)
      ..lineTo(c.dx, c.dy)
      ..lineTo(d.dx, d.dy)
      ..close();
  } else {
    path
      ..moveTo(a.dx, a.dy)
      ..lineTo(d.dx, d.dy)
      ..lineTo(c.dx, c.dy)
      ..lineTo(b.dx, b.dy)
      ..close();
  }
}

/// Filled outline of a stroke: a disc at every sample joined by quads. All
/// sub-paths share one orientation, so self-overlap never leaves holes and a
/// translucent stroke is painted with uniform opacity.
Path outlinePath(List<StrokeSample> samples) {
  final path = Path()..fillType = PathFillType.nonZero;
  if (samples.isEmpty) return path;
  void disc(StrokeSample s) {
    final r = math.max(s.radius, 0.15);
    path.addOval(Rect.fromCircle(center: s.offset, radius: r));
  }

  disc(samples.first);
  for (var i = 1; i < samples.length; i++) {
    final a = samples[i - 1], b = samples[i];
    final d = b.offset - a.offset;
    final len = d.distance;
    if (len < 1e-6) continue;
    final n = Offset(-d.dy / len, d.dx / len);
    final ra = math.max(a.radius, 0.15), rb = math.max(b.radius, 0.15);
    _addQuad(path, a.offset + n * ra, b.offset + n * rb, b.offset - n * rb, a.offset - n * ra);
    disc(b);
  }
  return path;
}

/// Polygon outline (left side forward, right side back) used for vector
/// export where a single contour per stroke keeps files small.
List<Offset> outlinePolygon(List<StrokeSample> samples, {int capSegments = 6}) {
  if (samples.isEmpty) return const [];
  if (samples.length == 1) {
    final s = samples.first;
    return [
      for (var i = 0; i < 12; i++)
        Offset(s.x + s.radius * math.cos(i * math.pi / 6), s.y + s.radius * math.sin(i * math.pi / 6)),
    ];
  }
  final left = <Offset>[], right = <Offset>[];
  for (var i = 0; i < samples.length; i++) {
    final a = samples[math.max(0, i - 1)].offset, b = samples[math.min(samples.length - 1, i + 1)].offset;
    final d = b - a;
    final len = d.distance;
    final n = len < 1e-6 ? const Offset(0, 1) : Offset(-d.dy / len, d.dx / len);
    final r = math.max(samples[i].radius, 0.15);
    left.add(samples[i].offset + n * r);
    right.add(samples[i].offset - n * r);
  }
  List<Offset> cap(StrokeSample s, Offset from, Offset to) {
    final c = s.offset;
    final a0 = math.atan2(from.dy - c.dy, from.dx - c.dx);
    var a1 = math.atan2(to.dy - c.dy, to.dx - c.dx);
    // Sweep the half circle on the outside of the stroke end.
    if (a1 > a0) a1 -= 2 * math.pi;
    return [
      for (var k = 1; k < capSegments; k++)
        c + Offset(math.cos(a0 + (a1 - a0) * k / capSegments), math.sin(a0 + (a1 - a0) * k / capSegments)) * s.radius,
    ];
  }

  return [
    ...left,
    ...cap(samples.last, left.last, right.last),
    ...right.reversed,
    ...cap(samples.first, right.first, left.first),
  ];
}

/// Cheap software prediction: extrapolates the last points by [aheadMs] along
/// the current velocity. Drawn for the live stroke only, never stored.
List<InkPoint> predictPoints(List<InkPoint> pts, {int aheadMs = 16, int count = 2}) {
  if (pts.length < 3) return const [];
  final a = pts[pts.length - 3], b = pts[pts.length - 1];
  final dt = math.max(1, pts[pts.length - 2].dt + b.dt);
  final vx = (b.x - a.x) / dt, vy = (b.y - a.y) / dt;
  if (vx.abs() + vy.abs() < 1e-4) return const [];
  return [
    for (var k = 1; k <= count; k++)
      InkPoint(b.x + vx * aheadMs * k / count, b.y + vy * aheadMs * k / count, b.pressure, b.tilt, aheadMs ~/ count),
  ];
}
