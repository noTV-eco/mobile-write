// Shared components: notebook covers, section tabs, headings, sheet rows and
// the ruled-sheet illustration of empty and error states.
import 'package:material_ui/material_ui.dart';

import '../ink/model.dart';
import '../theme.dart';

/// Round-1 cover colours were saturated plastics; show them as the nearest
/// cloth colour. Display only: the stored hex is never rewritten.
const _legacyCloth = {
  '#D43C52': '#B8474F',
  '#E08A00': '#D0663B',
  '#F2B400': '#D4A52A',
  '#17966A': '#2F6B57',
  '#1E8FA8': '#2D7F8C',
  '#3157C8': '#24427A',
  '#7A4FD0': '#7D6BB0',
  '#C2408F': '#C2577A',
  '#5B6170': '#5F6B78',
  '#202124': '#2C2E33',
};

/// Cover colour of a notebook (hex in the document, slate otherwise).
Color coverColorOf(String? cover) {
  if (cover == null || !cover.startsWith('#')) return const Color(0xFF5F6B78);
  return parseHexColor(_legacyCloth[cover.toUpperCase()] ?? cover);
}

/// A notebook cover: solid cloth colour, a darker spine band, the edge of the
/// pages on the open side and a ribbon when it is a favourite.
class NotebookCover extends StatelessWidget {
  const NotebookCover({super.key, required this.color, this.favorite = false, this.compact = false});

  final Color color;
  final bool favorite;

  /// Small list/sheet variant.
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return LayoutBuilder(
      builder: (context, box) {
        final w = box.maxWidth.isFinite ? box.maxWidth : 120.0;
        final h = box.maxHeight.isFinite ? box.maxHeight : w * 1.36;
        final pages = compact ? 2.0 : 4.0;
        final spine = (w * 0.12).clamp(4.0, 18.0);
        final radius = BorderRadius.horizontal(left: Radius.circular(compact ? 2 : 4), right: Radius.circular(compact ? 4 : Radii.sm));
        return SizedBox(
          width: w,
          height: h,
          child: Stack(
            children: [
              // Edge of the pages.
              Positioned(
                left: spine,
                top: pages,
                right: 0,
                bottom: pages,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: Theme.of(context).brightness == Brightness.dark ? const Color(0xFF9A9B9F) : const Color(0xFFFAFAF8),
                    borderRadius: radius,
                    border: Border.all(color: cs.outlineVariant),
                  ),
                ),
              ),
              Positioned(
                left: 0,
                top: 0,
                right: pages,
                bottom: 0,
                child: ClipRRect(
                  borderRadius: radius,
                  child: ColoredBox(
                    color: color,
                    child: Stack(
                      children: [
                        Positioned(
                          left: 0,
                          top: 0,
                          bottom: 0,
                          width: spine,
                          child: ColoredBox(color: Color.lerp(color, Colors.black, 0.18)!),
                        ),
                        if (favorite)
                          Positioned(
                            right: compact ? 3 : w * 0.12,
                            top: 0,
                            width: compact ? 5 : (w * 0.075).clamp(7.0, 12.0),
                            height: compact ? 10 : h * 0.2,
                            child: const RibbonMark(),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

/// A bookmark ribbon with a notched end.
class _RibbonPainter extends CustomPainter {
  const _RibbonPainter(this.color);
  final Color color;
  @override
  void paint(Canvas canvas, Size size) {
    final notch = size.width * 0.5;
    final path = Path()
      ..moveTo(0, 0)
      ..lineTo(size.width, 0)
      ..lineTo(size.width, size.height)
      ..lineTo(size.width / 2, size.height - notch)
      ..lineTo(0, size.height)
      ..close();
    canvas.drawPath(path, Paint()..color = color);
  }

  @override
  bool shouldRepaint(covariant _RibbonPainter old) => old.color != color;
}

/// Bookmark ribbon (favourites).
class RibbonMark extends StatelessWidget {
  const RibbonMark({super.key, this.color});
  final Color? color;
  @override
  Widget build(BuildContext context) => CustomPaint(painter: _RibbonPainter(color ?? NoemtTheme.ribbon));
}

/// A plain text tab; the selected one is ink navy with a short underline.
class SectionTab extends StatelessWidget {
  const SectionTab({super.key, required this.label, required this.selected, required this.onTap, this.onLongPress});
  final String label;
  final bool selected;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    return Semantics(
      button: true,
      selected: selected,
      label: label,
      excludeSemantics: true,
      child: InkWell(
        onTap: onTap,
        onLongPress: onLongPress,
        borderRadius: BorderRadius.circular(Radii.sm),
        child: Container(
          constraints: const BoxConstraints(minHeight: NoemtTheme.minTap),
          padding: const EdgeInsets.symmetric(horizontal: Space.md),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            mainAxisSize: MainAxisSize.min,
            children: [
              const SizedBox(height: 3),
              Text(
                label,
                maxLines: 1,
                style: theme.textTheme.labelLarge?.copyWith(
                  fontSize: 15,
                  fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                  color: selected ? cs.primary : cs.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 6),
              AnimatedContainer(
                duration: Motion.fast,
                curve: Motion.curve,
                height: 2,
                width: selected ? 20 : 0,
                decoration: BoxDecoration(color: cs.primary, borderRadius: BorderRadius.circular(1)),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Small sentence-case heading above a group (settings, sheets).
class SectionHeading extends StatelessWidget {
  const SectionHeading(this.text, {super.key, this.padding = const EdgeInsets.fromLTRB(Space.lg, Space.xl, Space.lg, Space.xs)});
  final String text;
  final EdgeInsetsGeometry padding;
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: padding,
      child: Semantics(
        header: true,
        child: Text(text, style: theme.textTheme.titleSmall?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
      ),
    );
  }
}

/// Rows separated by thin lines, no box around them.
class LineGroup extends StatelessWidget {
  const LineGroup({super.key, required this.children});
  final List<Widget> children;
  @override
  Widget build(BuildContext context) {
    final items = <Widget>[];
    for (final (i, c) in children.indexed) {
      if (i > 0) items.add(const Divider(height: 1, indent: Space.lg, endIndent: Space.lg));
      items.add(c);
    }
    return Column(mainAxisSize: MainAxisSize.min, children: items);
  }
}

/// A row in an action sheet: icon, title, optional hint.
class SheetAction extends StatelessWidget {
  const SheetAction({super.key, required this.icon, required this.title, this.subtitle, this.color, required this.onTap, this.leading});
  final IconData icon;
  final String title;
  final String? subtitle;
  final Color? color;
  final Widget? leading;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => ListTile(
    contentPadding: const EdgeInsets.symmetric(horizontal: Space.xl, vertical: 2),
    leading: leading ?? Icon(icon, color: color ?? Theme.of(context).colorScheme.onSurfaceVariant),
    title: Text(title, style: color == null ? null : TextStyle(color: color)),
    subtitle: subtitle == null ? null : Text(subtitle!),
    onTap: onTap,
  );
}

/// Heading at the top of a bottom sheet.
class SheetTitle extends StatelessWidget {
  const SheetTitle(this.text, {super.key, this.padding = const EdgeInsets.fromLTRB(Space.xl, 0, Space.xl, Space.md)});
  final String text;
  final EdgeInsetsGeometry padding;
  @override
  Widget build(BuildContext context) => Padding(
    padding: padding,
    child: Semantics(header: true, child: Text(text, style: Theme.of(context).textTheme.titleLarge)),
  );
}

/// A small ruled sheet with an icon on it: empty and error states.
class SheetIllustration extends StatelessWidget {
  const SheetIllustration({super.key, required this.icon, this.color, this.size = 1});
  final IconData icon;
  final Color? color;
  final double size;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return ExcludeSemantics(
      child: Container(
        width: 72 * size,
        height: 92 * size,
        decoration: BoxDecoration(
          color: cs.surfaceContainerLowest,
          borderRadius: BorderRadius.circular(Radii.sm),
          border: Border.all(color: cs.outlineVariant),
        ),
        child: CustomPaint(
          painter: _LinesPainter(cs.outlineVariant),
          child: Center(
            child: Icon(icon, size: 30 * size, color: color ?? cs.primary),
          ),
        ),
      ),
    );
  }
}

class _LinesPainter extends CustomPainter {
  const _LinesPainter(this.color);
  final Color color;
  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()
      ..color = color
      ..strokeWidth = 1;
    for (var y = size.height * 0.22; y < size.height - 8; y += size.height * 0.12) {
      canvas.drawLine(Offset(10, y), Offset(size.width - 10, y), p);
    }
  }

  @override
  bool shouldRepaint(covariant _LinesPainter old) => old.color != color;
}

/// The app's loading indicator: a thin ink-navy ring.
class Loading extends StatelessWidget {
  const Loading({super.key, this.size = 28});
  final double size;
  @override
  Widget build(BuildContext context) => SizedBox.square(dimension: size, child: const CircularProgressIndicator(strokeWidth: 2.5));
}
