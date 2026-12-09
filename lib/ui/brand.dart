import 'package:material_ui/material_ui.dart';

import '../l10n/l10n.dart';
import '../theme.dart';
import 'paper.dart';

/// The noTV Write mark: a lined page with one highlighted line, on ink navy.
/// Drawn flat, so it stays crisp and follows the theme.
class BrandLogo extends StatelessWidget {
  const BrandLogo({super.key, this.size = 72});
  final double size;

  @override
  Widget build(BuildContext context) {
    return ExcludeSemantics(
      child: Container(
        width: size,
        height: size,
        decoration: BoxDecoration(color: const Color(0xFF1F3B70), borderRadius: BorderRadius.circular(size * 0.22)),
        child: CustomPaint(painter: _MarkPainter(context.palette.highlight)),
      ),
    );
  }
}

class _MarkPainter extends CustomPainter {
  _MarkPainter(this.highlight);
  final Color highlight;
  @override
  void paint(Canvas canvas, Size s) {
    final w = s.width;
    final page = RRect.fromRectAndRadius(Rect.fromLTWH(w * 0.28, w * 0.22, w * 0.44, w * 0.56), Radius.circular(w * 0.04));
    canvas.drawRRect(page, Paint()..color = Colors.white);
    final line = Paint()
      ..color = const Color(0xFF1F3B70)
      ..strokeWidth = w * 0.03
      ..strokeCap = StrokeCap.round;
    final left = page.left + w * 0.07, right = page.right - w * 0.07;
    // The second line is highlighted.
    final hy = page.top + w * 0.25;
    canvas.drawRect(Rect.fromLTRB(left - w * 0.02, hy - w * 0.045, right - w * 0.06, hy + w * 0.045), Paint()..color = highlight);
    for (final (i, f) in [0.13, 0.25, 0.37].indexed) {
      final y = page.top + w * f;
      canvas.drawLine(Offset(left, y), Offset(i == 2 ? right - w * 0.1 : right, y), line);
    }
  }

  @override
  bool shouldRepaint(covariant _MarkPainter old) => old.highlight != highlight;
}

/// Launch screen: mark, name and a quiet progress ring.
class BrandSplash extends StatelessWidget {
  const BrandSplash({super.key, this.label});
  final String? label;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      body: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const BrandLogo(size: 72),
            const SizedBox(height: Space.lg),
            Text(context.s.tr('title'), style: theme.textTheme.titleLarge),
            const SizedBox(height: Space.xl),
            const Loading(size: 24),
            if (label != null) ...[
              const SizedBox(height: Space.md),
              Semantics(
                liveRegion: true,
                child: Text(label!, style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
