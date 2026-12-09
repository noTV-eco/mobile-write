// Tool palette: docked under the app bar on phones, or a floating panel
// that can be dragged and snaps to any screen edge (vertical on the sides).
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../data/settings.dart';
import '../editor/tools.dart';
import '../ink/model.dart';
import '../ink/render.dart';
import '../l10n/l10n.dart';
import '../theme.dart';
import 'paper.dart';
import 'sheets.dart';

const paletteTools = [
  EditorTool.pen,
  EditorTool.pencil,
  EditorTool.marker,
  EditorTool.highlighter,
  EditorTool.brush,
  EditorTool.eraser,
  EditorTool.lasso,
  EditorTool.text,
  EditorTool.tape,
  EditorTool.hand,
];

class ToolPalette extends StatelessWidget {
  const ToolPalette({
    super.key,
    required this.tools,
    required this.settings,
    this.vertical = false,
    required this.onInsertImage,
    required this.onInsertSticker,
    this.dragHandle,
  });

  final ToolState tools;
  final Settings settings;
  final bool vertical;
  final VoidCallback onInsertImage, onInsertSticker;
  final Widget? dragHandle;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([tools, settings]),
      builder: (context, _) {
        final s = context.s;
        final cs = Theme.of(context).colorScheme;
        final t = tools.tool;
        final items = <Widget>[
          ?dragHandle,
          for (final tool in paletteTools)
            _ToolButton(
              icon: tool.icon,
              label: s.tr(tool.labelKey),
              selected: t == tool,
              tint: tool.isInk ? parseHexColor(settings.toolColors[tool.name] ?? _defaultColor(tool)) : null,
              onTap: () {
                if (settings.haptics) HapticFeedback.selectionClick();
                if (t == tool) {
                  showToolOptions(context, tools);
                } else {
                  tools.select(tool);
                }
              },
              onLongPress: () {
                tools.select(tool);
                showToolOptions(context, tools);
              },
            ),
          _divider(cs),
          if (t.isInk || t == EditorTool.text) ...[
            for (final c in _quickColors()) _ColorButton(color: c, selected: tools.color == c, onTap: () => tools.setColor(c)),
            _ToolButton(icon: Icons.palette_outlined, label: s.tr('more_colors'), onTap: () => showToolOptions(context, tools)),
            _divider(cs),
          ],
          for (final f in settings.favourites.take(6))
            _FavouriteButton(preset: f, selected: tools.tool.isInk && tools.currentPreset == f, onTap: () => tools.applyPreset(f)),
          if (t.isInk)
            _ToolButton(
              icon: settings.favourites.contains(tools.currentPreset) ? Icons.star_rounded : Icons.star_border_rounded,
              label: s.tr('favourite_tool'),
              onTap: tools.toggleFavourite,
            ),
          _divider(cs),
          _ToolButton(icon: Icons.straighten_rounded, label: s.tr('ruler'), selected: tools.ruler, onTap: tools.toggleRuler),
          _ToolButton(icon: Icons.add_photo_alternate_outlined, label: s.tr('insert_image'), onTap: onInsertImage),
          _ToolButton(icon: Icons.emoji_emotions_outlined, label: s.tr('insert_sticker'), onTap: onInsertSticker),
        ];
        return SingleChildScrollView(
          scrollDirection: vertical ? Axis.vertical : Axis.horizontal,
          padding: const EdgeInsets.all(Space.xs + 2),
          child: vertical ? Column(mainAxisSize: MainAxisSize.min, children: items) : Row(mainAxisSize: MainAxisSize.min, children: items),
        );
      },
    );
  }

  Widget _divider(ColorScheme cs) => Padding(
    padding: EdgeInsets.symmetric(horizontal: vertical ? 0 : Space.xs + 2, vertical: vertical ? Space.xs + 2 : 0),
    child: SizedBox(
      width: vertical ? 24 : 1,
      height: vertical ? 1 : 24,
      child: ColoredBox(color: cs.outlineVariant),
    ),
  );

  List<String> _quickColors() {
    if (tools.inkTool() == 'highlighter') return highlighterPalette.take(4).toList();
    final base = ['#202124', '#3157C8', '#D43C52', '#17966A'];
    if (!base.contains(tools.color)) return [tools.color, ...base.take(3)];
    return base;
  }

  String _defaultColor(EditorTool t) => switch (t) {
    EditorTool.highlighter => '#F2E94E',
    EditorTool.marker => '#3157C8',
    EditorTool.pencil => '#5B6170',
    _ => '#202124',
  };
}

class _ToolButton extends StatelessWidget {
  const _ToolButton({required this.icon, required this.label, required this.onTap, this.selected = false, this.tint, this.onLongPress});
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;
  final bool selected;
  final Color? tint;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Tooltip(
      message: label,
      child: Semantics(
        button: true,
        selected: selected,
        label: label,
        excludeSemantics: true,
        child: InkWell(
          onTap: onTap,
          onLongPress: onLongPress,
          borderRadius: BorderRadius.circular(Radii.md),
          child: AnimatedContainer(
            duration: Motion.fast,
            curve: Motion.curve,
            width: 48,
            height: 48,
            decoration: BoxDecoration(
              color: selected ? cs.primaryContainer : Colors.transparent,
              borderRadius: BorderRadius.circular(Radii.md),
            ),
            child: Stack(
              alignment: Alignment.center,
              children: [
                AnimatedSlide(
                  duration: Motion.fast,
                  curve: Motion.curve,
                  offset: Offset(0, selected && tint != null ? -0.08 : 0),
                  child: Icon(icon, color: selected ? cs.onPrimaryContainer : cs.onSurface.withValues(alpha: 0.82)),
                ),
                if (tint != null)
                  Positioned(
                    bottom: 6,
                    child: AnimatedContainer(
                      duration: Motion.fast,
                      width: selected ? 18 : 12,
                      height: 4,
                      decoration: BoxDecoration(
                        color: tint,
                        borderRadius: BorderRadius.circular(2),
                        border: tint!.computeLuminance() > 0.85 ? Border.all(color: cs.outline, width: 0.5) : null,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ColorButton extends StatelessWidget {
  const _ColorButton({required this.color, required this.selected, required this.onTap});
  final String color;
  final bool selected;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Semantics(
      button: true,
      selected: selected,
      label: '${context.s.tr('color')} $color',
      excludeSemantics: true,
      child: InkResponse(
        onTap: onTap,
        radius: 24,
        child: SizedBox(
          width: 40,
          height: 48,
          child: Center(
            child: AnimatedContainer(
              duration: Motion.fast,
              curve: Motion.curve,
              width: 30,
              height: 30,
              padding: EdgeInsets.all(selected ? 3 : 0),
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(color: selected ? cs.primary : Colors.transparent, width: 2),
              ),
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: parseHexColor(color),
                  shape: BoxShape.circle,
                  border: Border.all(color: cs.onSurface.withValues(alpha: 0.14)),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _FavouriteButton extends StatelessWidget {
  const _FavouriteButton({required this.preset, required this.selected, required this.onTap});
  final ToolPreset preset;
  final bool selected;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tool = EditorTool.values.asNameMap()[preset.tool] ?? EditorTool.pen;
    final label = '${context.s.tr(tool.labelKey)} ${preset.color} ${preset.width}';
    return Tooltip(
      message: label,
      child: Semantics(
        button: true,
        selected: selected,
        label: label,
        excludeSemantics: true,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(Radii.md),
          child: Container(
            width: 48,
            height: 48,
            decoration: BoxDecoration(
              color: selected ? cs.primaryContainer : null,
              borderRadius: BorderRadius.circular(Radii.md),
            ),
            child: Center(
              child: Container(
                width: 30,
                height: 30,
                decoration: BoxDecoration(color: parseHexColor(preset.color).withValues(alpha: preset.tool == 'highlighter' ? 0.6 : 1), shape: BoxShape.circle),
                child: Center(child: Container(width: preset.width.clamp(2, 14), height: preset.width.clamp(2, 14), decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.85), shape: BoxShape.circle))),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Options for the selected tool: colours, width, eraser mode, lasso shape.
Future<void> showToolOptions(BuildContext context, ToolState tools) => showModalBottomSheet<void>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  builder: (_) => ListenableBuilder(listenable: tools, builder: (context, _) => _ToolOptions(tools: tools)),
);

class _ToolOptions extends StatelessWidget {
  const _ToolOptions({required this.tools});
  final ToolState tools;

  @override
  Widget build(BuildContext context) {
    final s = context.s;
    final theme = Theme.of(context);
    final t = tools.tool;
    final children = <Widget>[
      Row(children: [
        IconTile(icon: t.icon, size: 44),
        const SizedBox(width: Space.md),
        Expanded(child: Semantics(header: true, child: Text(s.tr(t.labelKey), style: theme.textTheme.headlineSmall))),
      ]),
      const SizedBox(height: Space.lg),
    ];
    if (t.isInk || t == EditorTool.text) {
      final palette = tools.inkTool() == 'highlighter' ? highlighterPalette : inkPalette;
      children.addAll([
        SectionLabel(s.tr('color'), padding: const EdgeInsets.only(bottom: Space.xs)),
        ColorDots(colors: palette, selected: tools.color, onSelect: tools.setColor),
        const SizedBox(height: Space.lg),
        SectionLabel(s.tr('stroke_width'), padding: const EdgeInsets.only(bottom: Space.sm)),
        Wrap(
          spacing: Space.sm,
          children: [
            for (final w in widthChoices[tools.inkTool()]!)
              ChoiceChip(
                selected: tools.width == w,
                onSelected: (_) => tools.setWidth(w),
                label: Container(
                  width: 28,
                  height: 20,
                  alignment: Alignment.center,
                  child: Container(width: 26, height: w.clamp(1, 14), decoration: BoxDecoration(color: parseHexColor(tools.color), borderRadius: BorderRadius.circular(8))),
                ),
                tooltip: '${w.toStringAsFixed(w % 1 == 0 ? 0 : 2)} pt',
              ),
          ],
        ),
        Slider(
          min: 0.5,
          max: tools.inkTool() == 'highlighter' ? 40 : 16,
          value: tools.width.clamp(0.5, tools.inkTool() == 'highlighter' ? 40 : 16),
          label: tools.width.toStringAsFixed(1),
          divisions: tools.inkTool() == 'highlighter' ? 79 : 31,
          onChanged: tools.setWidth,
          semanticFormatterCallback: (v) => '${s.tr('stroke_width')} ${v.toStringAsFixed(1)}',
        ),
        _Preview(tools: tools),
      ]);
    } else if (t == EditorTool.eraser) {
      children.addAll([
        SegmentedButton<EraserMode>(
          segments: [
            ButtonSegment(value: EraserMode.stroke, icon: const Icon(Icons.gesture_rounded), label: Text(s.tr('eraser_stroke'))),
            ButtonSegment(value: EraserMode.pixel, icon: const Icon(Icons.blur_on_rounded), label: Text(s.tr('eraser_pixel'))),
          ],
          selected: {tools.eraserMode},
          onSelectionChanged: (v) => tools.setEraserMode(v.first),
        ),
        const SizedBox(height: Space.lg),
        SectionLabel(s.tr('eraser_size'), padding: const EdgeInsets.only(bottom: Space.xs)),
        Slider(min: 4, max: 60, divisions: 28, value: tools.eraserSize, label: tools.eraserSize.round().toString(), onChanged: tools.setEraserSize),
      ]);
    } else if (t == EditorTool.lasso) {
      children.add(SegmentedButton<LassoMode>(
        segments: [
          ButtonSegment(value: LassoMode.freeform, icon: const Icon(Icons.gesture_rounded), label: Text(s.tr('lasso_free'))),
          ButtonSegment(value: LassoMode.rect, icon: const Icon(Icons.crop_square_rounded), label: Text(s.tr('lasso_rect'))),
        ],
        selected: {tools.lassoMode},
        onSelectionChanged: (v) => tools.setLassoMode(v.first),
      ));
    } else {
      children.add(Text(s.tr('${t.labelKey}_hint'), style: theme.textTheme.bodyMedium));
    }
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(Space.xl, 0, Space.xl, Space.xl),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children),
    );
  }
}

class _Preview extends StatelessWidget {
  const _Preview({required this.tools});
  final ToolState tools;
  @override
  Widget build(BuildContext context) => Container(
    height: 76,
    margin: const EdgeInsets.only(top: Space.md),
    decoration: BoxDecoration(
      color: const Color(0xFFFFFEFA),
      borderRadius: BorderRadius.circular(Radii.md),
      boxShadow: context.palette.lift(0.5),
    ),
    clipBehavior: Clip.antiAlias,
    child: CustomPaint(
      painter: _RulesPainter(),
      foregroundPainter: _PreviewPainter(tools.inkTool(), tools.color, tools.width, tools.alpha),
    ),
  );
}

/// Faint ruled lines behind the stroke preview.
class _RulesPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()
      ..color = const Color(0xFFD5E1EA)
      ..strokeWidth = 1;
    for (var y = 18.0; y < size.height; y += 18) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y), p);
    }
    canvas.drawLine(const Offset(28, 0), Offset(28, size.height), Paint()
      ..color = const Color(0x55D43C52)
      ..strokeWidth = 1.2);
  }

  @override
  bool shouldRepaint(covariant CustomPainter old) => false;
}

class _PreviewPainter extends CustomPainter {
  _PreviewPainter(this.tool, this.color, this.width, this.alpha);
  final String tool, color;
  final double width, alpha;
  @override
  void paint(Canvas canvas, Size size) {
    // A sample wave with rising pressure, drawn with the real renderer.
    final pts = <InkPoint>[
      for (var i = 0; i <= 40; i++)
        InkPoint.input(16 + i * (size.width - 32) / 40, size.height / 2 + 14 * math.sin(i / 6), 0.2 + 0.7 * i / 40, 0, 12),
    ];
    final s = InkStroke(id: 'p', tool: tool, color: color, alpha: alpha, width: width, points: pts, ts: 0);
    paintStroke(canvas, s);
  }

  @override
  bool shouldRepaint(covariant _PreviewPainter old) => old.tool != tool || old.color != color || old.width != width;
}
