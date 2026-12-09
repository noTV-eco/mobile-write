import 'package:material_ui/material_ui.dart';

import '../theme.dart';

/// The noemt Write glyph (assets/brand/app_icon.png) on a soft rounded tile.
class BrandLogo extends StatelessWidget {
  const BrandLogo({super.key, this.size = 88});
  final double size;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Container(
      width: size,
      height: size,
      padding: EdgeInsets.all(size * 0.16),
      decoration: BoxDecoration(
        color: cs.surface,
        borderRadius: BorderRadius.circular(size * 0.28),
        border: Border.all(color: cs.outlineVariant),
        boxShadow: [BoxShadow(color: cs.primary.withValues(alpha: 0.12), blurRadius: 24, offset: const Offset(0, 8))],
      ),
      child: Image.asset('assets/brand/app_icon.png', filterQuality: FilterQuality.medium, excludeFromSemantics: true),
    );
  }
}

/// Launch screen: logo + subtle progress.
class BrandSplash extends StatelessWidget {
  const BrandSplash({super.key, this.label});
  final String? label;

  @override
  Widget build(BuildContext context) => Scaffold(
    body: Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const BrandLogo(size: 96),
          const SizedBox(height: Space.xl),
          const SizedBox(width: 120, child: LinearProgressIndicator(minHeight: 3)),
          if (label != null) ...[
            const SizedBox(height: Space.md),
            Text(label!, style: Theme.of(context).textTheme.bodySmall?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant)),
          ],
        ],
      ),
    ),
  );
}
