// Signature components of the "paper and ink" look: notebook covers, divider
// tabs, paper illustrations, the drawn-ink loader and small motion helpers.
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

import '../ink/model.dart';
import '../theme.dart';

/// Muted ink colours for subjects, picked by a stable hash of the name.
const _subjectInks = [
  Color(0xFF2F7D6D),
  Color(0xFFB5532F),
  Color(0xFF3E5BA9),
  Color(0xFF8A5A9E),
  Color(0xFFA7791E),
  Color(0xFF4F7A2E),
  Color(0xFFB23F63),
  Color(0xFF2F6E8F),
];

Color subjectColor(String name) {
  var h = 0;
  for (final c in name.codeUnits) {
    h = (h * 31 + c) & 0x7fffffff;
  }
  return _subjectInks[h % _subjectInks.length];
}

/// Cover colour of a notebook (hex in the document, neutral slate otherwise).
Color coverColorOf(String? cover) => parseHexColor(cover?.startsWith('#') == true ? cover! : '#5B6170');

/// A notebook drawn as an object: cover with spine, stitching, an elastic band,
/// a paper title label and page edges peeking out.
class NotebookCover extends StatelessWidget {
  const NotebookCover({super.key, required this.color, this.title, this.favorite = false, this.compact = false, this.pageEdges = true, this.elevated = true});

  final Color color;

  /// Shown on the paper label; null hides the label.
  final String? title;
  final bool favorite;

  /// Small list/sheet variant: no stitching or band, thinner edges.
  final bool compact;
  final bool pageEdges;
  final bool elevated;

  @override
  Widget build(BuildContext context) {
    final pal = context.palette;
    return LayoutBuilder(
      builder: (context, box) {
        final w = box.maxWidth.isFinite ? box.maxWidth : 120.0;
        final h = box.maxHeight.isFinite ? box.maxHeight : w * 1.38;
        final edge = pageEdges ? (compact ? 2.0 : math.max(3.0, w * 0.035)) : 0.0;
        final rRight = compact ? 4.0 : math.max(6.0, w * 0.07);
        final radius = BorderRadius.only(
          topLeft: const Radius.circular(3),
          bottomLeft: const Radius.circular(3),
          topRight: Radius.circular(rRight),
          bottomRight: Radius.circular(rRight),
        );
        Widget sheet(double inset) => Positioned(
          left: inset * 2,
          top: inset,
          right: edge * 2 - inset * 2,
          bottom: edge - inset,
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: pal.sheet,
              borderRadius: radius,
              border: Border.all(color: pal.shadow.withValues(alpha: 0.16), width: 0.6),
            ),
          ),
        );
        final spine = math.max(compact ? 4.0 : 7.0, w * 0.11);
        final dark = color.computeLuminance() < 0.08;
        return SizedBox(
          width: w,
          height: h,
          child: Stack(
            children: [
              if (pageEdges) ...[sheet(edge), sheet(edge / 2)],
              Positioned(
                left: 0,
                top: 0,
                right: edge * 2,
                bottom: edge,
                child: DecoratedBox(
                  decoration: BoxDecoration(color: color, borderRadius: radius, boxShadow: elevated ? pal.lift(compact ? 0.4 : 1) : null),
                  child: ClipRRect(
                    borderRadius: radius,
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        // Soft light from the top left, shade towards the bottom right.
                        DecoratedBox(
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              begin: Alignment.topLeft,
                              end: Alignment.bottomRight,
                              colors: [
                                Colors.white.withValues(alpha: dark ? 0.10 : 0.16),
                                Colors.white.withValues(alpha: 0),
                                Colors.black.withValues(alpha: 0.14),
                              ],
                              stops: const [0, 0.45, 1],
                            ),
                          ),
                        ),
                        Positioned(
                          left: 0,
                          top: 0,
                          bottom: 0,
                          width: spine,
                          child: CustomPaint(painter: _SpinePainter(stitches: !compact)),
                        ),
                        if (!compact)
                          Positioned(
                            right: w * 0.12,
                            top: 0,
                            bottom: 0,
                            width: math.max(3.0, w * 0.045),
                            child: ColoredBox(color: Colors.black.withValues(alpha: 0.22)),
                          ),
                        if (title != null && !compact) _label(context, w, h - edge, spine),
                      ],
                    ),
                  ),
                ),
              ),
              if (favorite)
                Positioned(
                  right: w * 0.12 + (compact ? 0 : math.max(3.0, w * 0.045)) + (compact ? 2 : w * 0.05) + edge * 2,
                  top: 0,
                  width: compact ? 7 : math.max(9.0, w * 0.09),
                  height: compact ? 14 : math.max(18.0, h * 0.16),
                  child: CustomPaint(painter: _RibbonPainter(pal.ochre)),
                ),
            ],
          ),
        );
      },
    );
  }

  Widget _label(BuildContext context, double w, double h, double spine) {
    final pal = context.palette;
    final scaler = MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.15);
    final font = (w * 0.085).clamp(8.5, 17.0);
    final left = spine + w * 0.07;
    final right = w * 0.12 + math.max(3.0, w * 0.045) + w * 0.05;
    final maxH = h * 0.5;
    final lineH = scaler.scale(font) * 1.22;
    // Chrome inside the label: 17 padding + ~10 for the two rules.
    final lines = ((maxH - 27) / lineH).floor().clamp(1, 3);
    return Positioned(
      left: left,
      right: right,
      top: h * 0.16,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: maxH),
        child: Container(
          padding: EdgeInsets.fromLTRB(6, 8, 6, 9),
          decoration: BoxDecoration(
            color: pal.sheet,
            borderRadius: BorderRadius.circular(3),
            boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.18), blurRadius: 2, offset: const Offset(0, 1))],
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(height: 1.2, margin: const EdgeInsets.only(bottom: 2), color: color.withValues(alpha: 0.55)),
              Container(height: 0.8, margin: const EdgeInsets.only(bottom: 6), color: color.withValues(alpha: 0.35)),
              Flexible(
                child: Text(
                  title!.isEmpty ? ' ' : title!,
                  maxLines: lines,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  textScaler: scaler,
                  style: NoemtTheme.serif(TextStyle(fontSize: font, height: 1.18, fontWeight: FontWeight.w600, color: const Color(0xFF26302E))),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SpinePainter extends CustomPainter {
  _SpinePainter({required this.stitches});
  final bool stitches;
  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(Offset.zero & size, Paint()..color = Colors.black.withValues(alpha: 0.24));
    canvas.drawRect(Rect.fromLTWH(size.width - 1, 0, 1, size.height), Paint()..color = Colors.white.withValues(alpha: 0.12));
    if (!stitches) return;
    final p = Paint()
      ..color = Colors.white.withValues(alpha: 0.38)
      ..strokeWidth = 1
      ..strokeCap = StrokeCap.round;
    final x = size.width + 4;
    for (var y = 6.0; y < size.height - 6; y += 7) {
      canvas.drawLine(Offset(x, y), Offset(x, y + 3.2), p);
    }
  }

  @override
  bool shouldRepaint(covariant _SpinePainter old) => old.stitches != stitches;
}

/// A bookmark ribbon with a notched end.
class _RibbonPainter extends CustomPainter {
  _RibbonPainter(this.color);
  final Color color;
  @override
  void paint(Canvas canvas, Size size) {
    final path = Path()
      ..moveTo(0, 0)
      ..lineTo(size.width, 0)
      ..lineTo(size.width, size.height)
      ..lineTo(size.width / 2, size.height - size.width * 0.55)
      ..lineTo(0, size.height)
      ..close();
    canvas.drawShadow(path, Colors.black, 1.5, false);
    canvas.drawPath(path, Paint()..color = color);
    canvas.drawRect(Rect.fromLTWH(0, 0, size.width, 1.5), Paint()..color = Colors.black.withValues(alpha: 0.2));
  }

  @override
  bool shouldRepaint(covariant _RibbonPainter old) => old.color != color;
}

/// Bookmark-ribbon icon used where a star would be generic.
class RibbonMark extends StatelessWidget {
  const RibbonMark({super.key, this.size = 18, this.color});
  final double size;
  final Color? color;
  @override
  Widget build(BuildContext context) => SizedBox(
    width: size * 0.6,
    height: size,
    child: CustomPaint(painter: _RibbonPainter(color ?? context.palette.ochre)),
  );
}

/// Divider tab of a ring binder: the selected tab joins the sheet below it.
class IndexTab extends StatelessWidget {
  const IndexTab({super.key, required this.label, required this.selected, required this.onTap, this.icon, this.color, this.onLongPress});
  final String label;
  final IconData? icon;
  final Color? color;
  final bool selected;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final ink = color ?? cs.primary;
    return Semantics(
      button: true,
      selected: selected,
      child: Padding(
        padding: const EdgeInsets.only(right: 3),
        child: Material(
          color: selected ? cs.surface : cs.surfaceContainerHigh.withValues(alpha: 0.7),
          borderRadius: const BorderRadius.vertical(top: Radius.circular(Radii.sm)),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            onLongPress: onLongPress,
            child: AnimatedContainer(
              duration: Motion.fast,
              curve: Motion.curve,
              constraints: const BoxConstraints(minHeight: NoemtTheme.minTap),
              padding: const EdgeInsets.symmetric(horizontal: 14),
              decoration: BoxDecoration(
                border: Border(
                  top: BorderSide(
                    color: ink.withValues(alpha: selected ? 1 : 0.55),
                    width: selected ? 4 : 3,
                  ),
                ),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (icon != null) ...[Icon(icon, size: 17, color: selected ? ink : cs.onSurfaceVariant), const SizedBox(width: 6)],
                  Text(
                    label,
                    style: theme.textTheme.labelLarge?.copyWith(
                      color: selected ? cs.onSurface : cs.onSurfaceVariant,
                      fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Eyebrow label above a section (small caps feel).
class SectionLabel extends StatelessWidget {
  const SectionLabel(this.text, {super.key, this.padding = const EdgeInsets.fromLTRB(Space.xl, Space.xl, Space.xl, Space.sm), this.color});
  final String text;
  final EdgeInsetsGeometry padding;
  final Color? color;
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: padding,
      child: Semantics(
        header: true,
        child: Text(text.toUpperCase(), style: theme.textTheme.labelSmall?.copyWith(color: color ?? theme.colorScheme.primary, letterSpacing: 1.4)),
      ),
    );
  }
}

/// Rounded tonal group (settings, sheets) with hairline dividers between children.
class PaperGroup extends StatelessWidget {
  const PaperGroup({super.key, required this.children, this.margin = const EdgeInsets.symmetric(horizontal: Space.lg)});
  final List<Widget> children;
  final EdgeInsetsGeometry margin;
  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final items = <Widget>[];
    for (final (i, c) in children.indexed) {
      if (i > 0) items.add(Divider(height: 1, indent: Space.lg, endIndent: Space.lg, color: cs.outlineVariant.withValues(alpha: 0.8)));
      items.add(c);
    }
    return Padding(
      padding: margin,
      child: Material(
        color: cs.surface,
        borderRadius: BorderRadius.circular(Radii.lg),
        clipBehavior: Clip.antiAlias,
        child: ListTileTheme.merge(
          shape: const RoundedRectangleBorder(),
          child: Column(mainAxisSize: MainAxisSize.min, children: items),
        ),
      ),
    );
  }
}

/// Square tonal icon tile (leading of menu rows and sheet headers).
class IconTile extends StatelessWidget {
  const IconTile({super.key, required this.icon, this.color, this.size = 40});
  final IconData icon;
  final Color? color;
  final double size;
  @override
  Widget build(BuildContext context) {
    final c = color ?? Theme.of(context).colorScheme.primary;
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(color: c.withValues(alpha: 0.14), borderRadius: BorderRadius.circular(size * 0.3)),
      child: Icon(icon, color: c, size: size * 0.52),
    );
  }
}

/// A row in an action sheet: tonal icon tile, title, optional hint.
class SheetAction extends StatelessWidget {
  const SheetAction({super.key, required this.icon, required this.title, this.subtitle, this.color, required this.onTap});
  final IconData icon;
  final String title;
  final String? subtitle;
  final Color? color;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => ListTile(
    contentPadding: const EdgeInsets.symmetric(horizontal: Space.xl, vertical: 2),
    leading: IconTile(icon: icon, color: color),
    title: Text(title),
    subtitle: subtitle == null ? null : Text(subtitle!),
    onTap: onTap,
  );
}

/// Serif heading at the top of a bottom sheet.
class SheetTitle extends StatelessWidget {
  const SheetTitle(this.text, {super.key, this.padding = const EdgeInsets.fromLTRB(Space.xl, 0, Space.xl, Space.md)});
  final String text;
  final EdgeInsetsGeometry padding;
  @override
  Widget build(BuildContext context) => Padding(
    padding: padding,
    child: Semantics(header: true, child: Text(text, style: Theme.of(context).textTheme.headlineSmall)),
  );
}

/// Two loose sheets of paper with a tonal badge: used by empty and error states.
class PaperIllustration extends StatelessWidget {
  const PaperIllustration({super.key, required this.icon, this.color, this.size = 1});
  final IconData icon;
  final Color? color;
  final double size;

  @override
  Widget build(BuildContext context) {
    final pal = context.palette;
    final cs = Theme.of(context).colorScheme;
    final c = color ?? cs.primary;
    final w = 104 * size, h = 124 * size;
    Widget page(double angle, Offset at, {bool front = false}) => Positioned(
      left: at.dx,
      top: at.dy,
      child: Transform.rotate(
        angle: angle,
        child: Container(
          width: w * 0.72,
          height: h * 0.82,
          decoration: BoxDecoration(
            color: front ? pal.sheet : Color.lerp(pal.sheet, cs.surfaceContainerHighest, 0.5),
            borderRadius: BorderRadius.circular(4 * size),
            boxShadow: pal.lift(0.6),
          ),
          child: front
              ? CustomPaint(
                  painter: _RuledPainter(rule: const Color(0xFFBFD3E0), margin: c.withValues(alpha: 0.5)),
                )
              : null,
        ),
      ),
    );
    return ExcludeSemantics(
      child: SizedBox(
        width: w + 24 * size,
        height: h + 8 * size,
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            page(-0.12, Offset(4 * size, 10 * size)),
            page(0.06, Offset(22 * size, 2 * size), front: true),
            Positioned(
              right: 0,
              bottom: 0,
              child: Container(
                width: 52 * size,
                height: 52 * size,
                decoration: BoxDecoration(
                  color: Color.alphaBlend(c.withValues(alpha: 0.16), cs.surface),
                  shape: BoxShape.circle,
                  border: Border.all(color: cs.surface, width: 3 * size),
                  boxShadow: pal.lift(0.5),
                ),
                child: Icon(icon, color: c, size: 26 * size),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _RuledPainter extends CustomPainter {
  _RuledPainter({required this.rule, required this.margin});
  final Color rule, margin;
  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()
      ..color = rule
      ..strokeWidth = 1;
    for (var y = size.height * 0.24; y < size.height - 6; y += size.height * 0.105) {
      canvas.drawLine(Offset(4, y), Offset(size.width - 4, y), p);
    }
    canvas.drawLine(
      Offset(size.width * 0.2, 0),
      Offset(size.width * 0.2, size.height),
      Paint()
        ..color = margin
        ..strokeWidth = 1.2,
    );
  }

  @override
  bool shouldRepaint(covariant _RuledPainter old) => old.rule != rule || old.margin != margin;
}

/// A handwritten loop that draws itself: the loading indicator of the app.
class InkLoader extends StatefulWidget {
  const InkLoader({super.key, this.width = 120, this.color});
  final double width;
  final Color? color;
  @override
  State<InkLoader> createState() => _InkLoaderState();
}

class _InkLoaderState extends State<InkLoader> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 1600));

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.of(context).disableAnimations) {
      _c.value = 0.6;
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
    final color = widget.color ?? Theme.of(context).colorScheme.primary;
    return ExcludeSemantics(
      child: SizedBox(
        width: widget.width,
        height: widget.width * 0.32,
        child: AnimatedBuilder(
          animation: _c,
          builder: (_, _) => CustomPaint(painter: _LoopPainter(_c.value, color)),
        ),
      ),
    );
  }
}

class _LoopPainter extends CustomPainter {
  _LoopPainter(this.t, this.color);
  final double t;
  final Color color;

  static Path _path(Size s) {
    // Cursive "eee"-like loops along a baseline.
    final p = Path()..moveTo(0, s.height * 0.72);
    final n = 4;
    final step = s.width / (n + 0.4);
    for (var i = 0; i < n; i++) {
      final x = i * step;
      p.cubicTo(x + step * 0.45, s.height * 0.78, x + step * 0.95, s.height * 0.30, x + step * 0.62, s.height * 0.12);
      p.cubicTo(x + step * 0.36, s.height * 0.02, x + step * 0.18, s.height * 0.62, x + step * 0.62, s.height * 0.76);
      p.cubicTo(x + step * 0.82, s.height * 0.84, x + step * 1.02, s.height * 0.74, x + step, s.height * 0.70);
    }
    p.quadraticBezierTo(s.width * 0.97, s.height * 0.66, s.width, s.height * 0.58);
    return p;
  }

  @override
  void paint(Canvas canvas, Size size) {
    final path = _path(size);
    final metric = path.computeMetrics().first;
    // 0-0.7 draw, 0.7-0.85 hold, 0.85-1 fade.
    final draw = (t / 0.7).clamp(0.0, 1.0);
    final fade = t < 0.85 ? 1.0 : 1 - (t - 0.85) / 0.15;
    final eased = Curves.easeInOutCubic.transform(draw);
    final part = metric.extractPath(0, metric.length * eased);
    final paint = Paint()
      ..color = color.withValues(alpha: fade)
      ..style = PaintingStyle.stroke
      ..strokeWidth = math.max(2.2, size.height * 0.07)
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    canvas.drawPath(part, paint);
    if (eased > 0 && eased < 1) {
      final tip = metric.getTangentForOffset(metric.length * eased)?.position;
      if (tip != null) canvas.drawCircle(tip, paint.strokeWidth * 0.9, Paint()..color = color.withValues(alpha: fade));
    }
  }

  @override
  bool shouldRepaint(covariant _LoopPainter old) => old.t != t || old.color != color;
}

/// Slight shrink while pressed (press feedback without fighting InkWell).
class PressScale extends StatefulWidget {
  const PressScale({super.key, required this.child, this.scale = 0.965});
  final Widget child;
  final double scale;
  @override
  State<PressScale> createState() => _PressScaleState();
}

class _PressScaleState extends State<PressScale> {
  bool _down = false;
  void _set(bool v) {
    if (_down != v) setState(() => _down = v);
  }

  @override
  Widget build(BuildContext context) => Listener(
    onPointerDown: (_) => _set(true),
    onPointerUp: (_) => _set(false),
    onPointerCancel: (_) => _set(false),
    child: AnimatedScale(scale: _down ? widget.scale : 1, duration: Motion.fast, curve: Motion.curve, child: widget.child),
  );
}

/// Fades and lifts its child in, staggered by [index] (first screenful only).
class Entrance extends StatefulWidget {
  const Entrance({super.key, required this.index, required this.child});
  final int index;
  final Widget child;
  @override
  State<Entrance> createState() => _EntranceState();
}

class _EntranceState extends State<Entrance> with SingleTickerProviderStateMixin {
  static const _step = 35, _run = 240;
  late final int _delay = math.min(widget.index, 10) * _step;
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: Duration(milliseconds: _delay + _run),
  );
  late final Animation<double> _a = CurvedAnimation(
    parent: _c,
    curve: Interval(_delay / (_delay + _run), 1, curve: Motion.curve),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_c.isDismissed) {
      if (MediaQuery.of(context).disableAnimations) {
        _c.value = 1;
      } else {
        _c.forward();
      }
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: _a,
    child: widget.child,
    builder: (_, child) => Opacity(
      opacity: _a.value,
      child: Transform.translate(offset: Offset(0, (1 - _a.value) * 14), child: child),
    ),
  );
}

/// Shimmering sheen for skeletons.
class Shimmer extends StatefulWidget {
  const Shimmer({super.key, required this.child});
  final Widget child;
  @override
  State<Shimmer> createState() => _ShimmerState();
}

class _ShimmerState extends State<Shimmer> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 1300));

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!MediaQuery.of(context).disableAnimations && !_c.isAnimating) _c.repeat();
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (MediaQuery.of(context).disableAnimations) return widget.child;
    final hi = Theme.of(context).colorScheme.surface;
    return AnimatedBuilder(
      animation: _c,
      child: widget.child,
      builder: (_, child) => ShaderMask(
        blendMode: BlendMode.srcATop,
        shaderCallback: (r) {
          final x = -r.width + _c.value * r.width * 3;
          return ui.Gradient.linear(
            Offset(x, 0),
            Offset(x + r.width, r.height * 0.4),
            [hi.withValues(alpha: 0), hi.withValues(alpha: 0.55), hi.withValues(alpha: 0)],
            const [0.2, 0.5, 0.8],
          );
        },
        child: child,
      ),
    );
  }
}
