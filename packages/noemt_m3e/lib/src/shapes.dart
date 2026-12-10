// M3E expressive shapes (a small part of the 35-shape library): rounded polygons and stars such as
// cookie, scallop/flower, sunny, clover and soft-burst, usable as ShapeBorder for avatars and badges,
// plus a morphing loading indicator that cycles between them.
import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:material_ui/material_ui.dart';

import 'tokens.dart';

/// A star-like closed shape: [points] lobes, inner radius ratio [innerRatio] (1 = polygon/circle),
/// [rounding] smooths lobes (0 sharp .. 1 round), [rotation] in turns.
@immutable
class M3eShapeSpec {
  const M3eShapeSpec(this.points, this.innerRatio, {this.rounding = 0.9, this.rotation = 0});

  final int points;
  final double innerRatio;
  final double rounding;
  final double rotation;

  static const circle = M3eShapeSpec(12, 1, rounding: 1);
  static const cookie4 = M3eShapeSpec(4, 0.78, rounding: 0.95, rotation: 0.125);
  static const cookie6 = M3eShapeSpec(6, 0.84, rounding: 0.95);
  static const cookie9 = M3eShapeSpec(9, 0.86, rounding: 0.95);
  static const cookie12 = M3eShapeSpec(12, 0.88, rounding: 0.95);
  static const scallop = M3eShapeSpec(8, 0.82, rounding: 1);
  static const flower = M3eShapeSpec(8, 0.64, rounding: 1);
  static const sunny = M3eShapeSpec(8, 0.86, rounding: 0.35);
  static const clover = M3eShapeSpec(4, 0.55, rounding: 1, rotation: 0.125);
  static const softBurst = M3eShapeSpec(10, 0.78, rounding: 0.7);
  static const pentagon = M3eShapeSpec(5, 0.8, rounding: 0.8, rotation: -0.25);

  /// The sequence the loading indicator morphs through (as in Material's LoadingIndicator).
  static const List<M3eShapeSpec> loadingSequence = [softBurst, cookie9, pentagon, cookie4, sunny, cookie12, clover];

  /// Smooth radius of the outline at angle [a] (radians), 0..1 of the outer radius.
  double radiusAt(double a) {
    final phase = (a / (2 * math.pi) - rotation) * points;
    // Cosine lobes give round scallops; sharpened toward a triangle wave when rounding < 1.
    final c = math.cos(2 * math.pi * phase);
    final tri = 1 - 2 * ((phase - phase.floorToDouble()) - 0.5).abs() * 2; // -1..1 triangle
    final wave = lerpDouble(tri, c, rounding.clamp(0.0, 1.0))!;
    final k = (wave + 1) / 2; // 0 inner .. 1 outer
    return innerRatio + (1 - innerRatio) * k;
  }

  Path path(Rect rect, {int samples = 144}) {
    final c = rect.center;
    final r = rect.shortestSide / 2;
    final p = Path();
    for (var i = 0; i <= samples; i++) {
      final a = 2 * math.pi * i / samples;
      final rr = r * radiusAt(a);
      final o = Offset(c.dx + rr * math.cos(a - math.pi / 2), c.dy + rr * math.sin(a - math.pi / 2));
      i == 0 ? p.moveTo(o.dx, o.dy) : p.lineTo(o.dx, o.dy);
    }
    return p..close();
  }

  static Path lerpPath(M3eShapeSpec a, M3eShapeSpec b, double t, Rect rect, {double turn = 0, int samples = 144}) {
    final c = rect.center;
    final r = rect.shortestSide / 2;
    final p = Path();
    for (var i = 0; i <= samples; i++) {
      final ang = 2 * math.pi * i / samples;
      final rr = r * lerpDouble(a.radiusAt(ang), b.radiusAt(ang), t)!;
      final ar = ang + turn * 2 * math.pi - math.pi / 2;
      final o = Offset(c.dx + rr * math.cos(ar), c.dy + rr * math.sin(ar));
      i == 0 ? p.moveTo(o.dx, o.dy) : p.lineTo(o.dx, o.dy);
    }
    return p..close();
  }
}

/// ShapeBorder from an [M3eShapeSpec] (avatars, badges, artwork masks).
class M3eShapeBorder extends OutlinedBorder {
  const M3eShapeBorder(this.spec, {super.side});

  final M3eShapeSpec spec;

  @override
  EdgeInsetsGeometry get dimensions => EdgeInsets.all(side.strokeInset);

  @override
  Path getInnerPath(Rect rect, {TextDirection? textDirection}) => spec.path(rect.deflate(side.strokeInset));

  @override
  Path getOuterPath(Rect rect, {TextDirection? textDirection}) => spec.path(rect);

  @override
  void paint(Canvas canvas, Rect rect, {TextDirection? textDirection}) {
    if (side.style == BorderStyle.none || side.width == 0) return;
    canvas.drawPath(spec.path(rect.deflate(side.width / 2)), side.toPaint());
  }

  @override
  ShapeBorder scale(double t) => M3eShapeBorder(spec, side: side.scale(t));

  @override
  M3eShapeBorder copyWith({BorderSide? side}) => M3eShapeBorder(spec, side: side ?? this.side);

  @override
  bool operator ==(Object other) => other is M3eShapeBorder && other.spec == spec && other.side == side;

  @override
  int get hashCode => Object.hash(spec, side);
}

/// Avatar in an expressive shape: initials (or a child image) on a tonal container.
class M3eShapeAvatar extends StatelessWidget {
  const M3eShapeAvatar({
    super.key,
    this.label,
    this.child,
    this.size = 40,
    this.spec = M3eShapeSpec.cookie9,
    this.background,
    this.foreground,
  });

  final String? label;
  final Widget? child;
  final double size;
  final M3eShapeSpec spec;
  final Color? background;
  final Color? foreground;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final fg = foreground ?? cs.onPrimaryContainer;
    final initials = (label ?? '').trim();
    final text = initials.isEmpty ? '' : initials.characters.first.toUpperCase();
    return Semantics(
      label: label,
      child: SizedBox.square(
        dimension: size,
        child: Material(
          color: background ?? cs.primaryContainer,
          shape: M3eShapeBorder(spec),
          clipBehavior: Clip.antiAlias,
          child: child ??
              Center(
                child: Text(
                  text,
                  style: TextStyle(color: fg, fontWeight: FontWeight.w700, fontSize: size * 0.42, height: 1),
                  textScaler: TextScaler.noScaling,
                ),
              ),
        ),
      ),
    );
  }
}

/// M3E loading indicator: a filled shape that rotates and morphs through [M3eShapeSpec.loadingSequence].
/// [contained] puts it on a round primary-container disc (for loading over content).
class M3eLoadingIndicator extends StatefulWidget {
  const M3eLoadingIndicator({super.key, this.size = 48, this.color, this.contained = false, this.semanticsLabel});

  final double size;
  final Color? color;
  final bool contained;
  final String? semanticsLabel;

  @override
  State<M3eLoadingIndicator> createState() => _M3eLoadingIndicatorState();
}

class _M3eLoadingIndicatorState extends State<M3eLoadingIndicator> with SingleTickerProviderStateMixin {
  static const _perShape = 650; // ms per morph
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: Duration(milliseconds: _perShape * M3eShapeSpec.loadingSequence.length),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (M3eMotion.reduced(context)) {
      _c.stop();
    } else if (!_c.isAnimating) {
      _c.repeat();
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
    final color = widget.color ?? (widget.contained ? cs.onPrimaryContainer : cs.primary);
    Widget body = RepaintBoundary(
      child: CustomPaint(
        size: Size.square(widget.size * (widget.contained ? 0.66 : 1)),
        painter: _MorphPainter(_c, color),
      ),
    );
    if (widget.contained) {
      body = Container(
        width: widget.size,
        height: widget.size,
        alignment: Alignment.center,
        decoration: BoxDecoration(color: cs.primaryContainer, shape: BoxShape.circle),
        child: body,
      );
    }
    return Semantics(label: widget.semanticsLabel, liveRegion: true, child: body);
  }
}

class _MorphPainter extends CustomPainter {
  _MorphPainter(this.anim, this.color) : super(repaint: anim);
  final Animation<double> anim;
  final Color color;
  static final Curve _spring = M3eMotion.fastSpatialCurve;

  @override
  void paint(Canvas canvas, Size size) {
    final seq = M3eShapeSpec.loadingSequence;
    final pos = anim.value * seq.length;
    final i = pos.floor() % seq.length;
    final local = pos - pos.floorToDouble();
    final t = _spring.transform(local.clamp(0.0, 1.0)).clamp(0.0, 1.1);
    final turn = anim.value * 2 + local * 0.15; // continuous spin plus a kick per morph
    final path = M3eShapeSpec.lerpPath(seq[i], seq[(i + 1) % seq.length], t.clamp(0.0, 1.0), Offset.zero & size, turn: turn, samples: 96);
    canvas.drawPath(path, Paint()..color = color..isAntiAlias = true);
  }

  @override
  bool shouldRepaint(covariant _MorphPainter old) => old.color != color;
}
