import 'package:material_ui/material_ui.dart';

import '../l10n/l10n.dart';
import '../theme.dart';
import 'paper.dart';

/// The noemt Write mark: a page with a folded corner and a stroke of ink,
/// on an ink-teal tile. Drawn, so it follows the theme and stays crisp.
class BrandLogo extends StatelessWidget {
  const BrandLogo({super.key, this.size = 88});
  final double size;

  @override
  Widget build(BuildContext context) {
    final pal = context.palette;
    final dark = Theme.of(context).brightness == Brightness.dark;
    return ExcludeSemantics(
      child: Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(size * 0.28),
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: dark ? const [Color(0xFF1C7D73), Color(0xFF0B4A44)] : const [Color(0xFF168276), Color(0xFF0A4F49)],
          ),
          boxShadow: pal.lift(size > 60 ? 1.2 : 0.6),
        ),
        child: CustomPaint(painter: _MarkPainter(pal.sheet)),
      ),
    );
  }
}

class _MarkPainter extends CustomPainter {
  _MarkPainter(this.paper);
  final Color paper;
  @override
  void paint(Canvas canvas, Size s) {
    final w = s.width;
    final page = Rect.fromLTWH(w * 0.27, w * 0.2, w * 0.46, w * 0.6);
    final fold = w * 0.13;
    final r = w * 0.03;
    final path = Path()
      ..moveTo(page.left + r, page.top)
      ..lineTo(page.right - fold, page.top)
      ..lineTo(page.right, page.top + fold)
      ..lineTo(page.right, page.bottom - r)
      ..quadraticBezierTo(page.right, page.bottom, page.right - r, page.bottom)
      ..lineTo(page.left + r, page.bottom)
      ..quadraticBezierTo(page.left, page.bottom, page.left, page.bottom - r)
      ..lineTo(page.left, page.top + r)
      ..quadraticBezierTo(page.left, page.top, page.left + r, page.top)
      ..close();
    canvas.drawShadow(path, Colors.black, w * 0.03, false);
    canvas.drawPath(path, Paint()..color = paper);
    // Folded corner.
    final ear = Path()
      ..moveTo(page.right - fold, page.top)
      ..lineTo(page.right - fold, page.top + fold)
      ..lineTo(page.right, page.top + fold)
      ..close();
    canvas.drawPath(ear, Paint()..color = const Color(0xFFD9CFBC));
    // Ruled lines.
    final rule = Paint()
      ..color = const Color(0xFFB9CCD6)
      ..strokeWidth = w * 0.012;
    for (var i = 0; i < 4; i++) {
      final y = page.top + page.height * (0.34 + i * 0.16);
      canvas.drawLine(Offset(page.left + page.width * 0.14, y), Offset(page.right - page.width * 0.12, y), rule);
    }
    // A handwritten stroke in ink teal.
    final ink = Path()
      ..moveTo(page.left + page.width * 0.12, page.top + page.height * 0.56)
      ..cubicTo(page.left + page.width * 0.3, page.top + page.height * 0.3, page.left + page.width * 0.38, page.top + page.height * 0.74,
          page.left + page.width * 0.55, page.top + page.height * 0.5)
      ..cubicTo(page.left + page.width * 0.68, page.top + page.height * 0.32, page.left + page.width * 0.74, page.top + page.height * 0.66,
          page.left + page.width * 0.92, page.top + page.height * 0.44);
    canvas.drawPath(ink, Paint()
      ..color = const Color(0xFF0E6B63)
      ..style = PaintingStyle.stroke
      ..strokeWidth = w * 0.045
      ..strokeCap = StrokeCap.round);
  }

  @override
  bool shouldRepaint(covariant _MarkPainter old) => old.paper != paper;
}

/// Wordmark: small spaced "NOEMT" over a serif "Write".
class BrandWordmark extends StatelessWidget {
  const BrandWordmark({super.key, this.size = 34, this.center = true});
  final double size;
  final bool center;
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    return Semantics(
      label: context.s.tr('title'),
      excludeSemantics: true,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: center ? CrossAxisAlignment.center : CrossAxisAlignment.start,
        children: [
          Text('NOEMT', style: theme.textTheme.labelSmall?.copyWith(color: cs.primary, letterSpacing: 3.2, fontSize: size * 0.32)),
          Text(
            'Write',
            style: NoemtTheme.serif(TextStyle(fontSize: size, height: 1.05, fontWeight: FontWeight.w600, letterSpacing: -0.6, color: cs.onSurface)),
          ),
        ],
      ),
    );
  }
}

/// Launch screen: mark, wordmark and the self-drawing ink loader.
class BrandSplash extends StatelessWidget {
  const BrandSplash({super.key, this.label});
  final String? label;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      body: Stack(children: [
        const Positioned.fill(child: PaperBackdrop()),
        Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const BrandLogo(size: 92),
              const SizedBox(height: Space.xl),
              const BrandWordmark(),
              const SizedBox(height: Space.xl),
              const InkLoader(width: 108),
              if (label != null) ...[
                const SizedBox(height: Space.sm),
                Semantics(
                  liveRegion: true,
                  child: Text(label!, style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
                ),
              ],
            ],
          ),
        ),
      ]),
    );
  }
}

/// Faint ruled lines with a margin rule, like the first page of a notebook.
/// Backdrop for full-screen brand moments (splash, onboarding, sign-in).
class PaperBackdrop extends StatelessWidget {
  const PaperBackdrop({super.key});
  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return ExcludeSemantics(
      child: CustomPaint(painter: _BackdropPainter(cs.outlineVariant.withValues(alpha: 0.6), cs.error.withValues(alpha: 0.18))),
    );
  }
}

class _BackdropPainter extends CustomPainter {
  _BackdropPainter(this.rule, this.margin);
  final Color rule, margin;
  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()
      ..color = rule
      ..strokeWidth = 1;
    for (var y = 96.0; y < size.height; y += 32) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y), p);
    }
    canvas.drawLine(Offset(44, 0), Offset(44, size.height), Paint()
      ..color = margin
      ..strokeWidth = 1.5);
  }

  @override
  bool shouldRepaint(covariant _BackdropPainter old) => old.rule != rule || old.margin != margin;
}
