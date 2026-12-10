// Appearance picker (colour style, colour, mode, contrast, size), the phone twin of the web theme picker.
// Writes the account theme, so every app on every device of the account follows.
import 'package:material_ui/material_ui.dart';

import 'account_theme.dart';
import 'm3e_strings.dart';
import 'scope.dart';
import 'shapes.dart';
import 'theme_builder.dart';
import 'theme_controller.dart';
import 'tokens.dart';
import 'widgets.dart';

/// Opens the appearance sheet for the controller in scope (no-op outside an [AccountThemeScope]).
Future<void> showAppearanceSheet(BuildContext context, {AccountThemeController? controller}) async {
  final c = controller ?? AccountThemeScope.maybeOf(context);
  if (c == null) return;
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (_) => AccountThemeScope(controller: c, child: const AppearanceSheet()),
  );
}

/// A list tile that opens the sheet (drop into any settings/account screen).
class AppearanceTile extends StatelessWidget {
  const AppearanceTile({super.key});

  @override
  Widget build(BuildContext context) {
    final s = M3eStrings.of(context);
    final t = accountThemeOf(context);
    return ListTile(
      leading: const Icon(Icons.palette_outlined),
      title: Text(s.tr('appearance')),
      subtitle: Text('${s.tr('scheme_${t.scheme}')} · ${s.tr('mode_${t.mode}')} · ${s.tr('scale_${t.scale}')}'),
      trailing: M3eShapeAvatar(spec: M3eShapeSpec.cookie9, size: 28, background: t.seed, label: ''),
      onTap: () => showAppearanceSheet(context),
    );
  }
}

class AppearanceSheet extends StatelessWidget {
  const AppearanceSheet({super.key});

  @override
  Widget build(BuildContext context) {
    final c = AccountThemeScope.maybeOf(context);
    if (c == null) return const SizedBox.shrink();
    final s = M3eStrings.of(context);
    final t = c.effective;
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final dark = Theme.of(context).brightness == Brightness.dark;

    Future<void> set(AccountTheme next) async {
      M3eHaptics.selection();
      final ok = await c.update(next);
      if (!ok && context.mounted) {
        ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text(s.tr('save_failed'))));
      }
    }

    Widget segmented<T extends Object>(List<T> values, T selected, String Function(T) label, void Function(T) onPick) =>
        SizedBox(
          width: double.infinity,
          child: SegmentedButton<T>(
            showSelectedIcon: false,
            segments: [for (final v in values) ButtonSegment<T>(value: v, label: Text(label(v), maxLines: 1, overflow: TextOverflow.ellipsis))],
            selected: {selected},
            onSelectionChanged: (v) => onPick(v.first),
          ),
        );

    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.75,
      maxChildSize: 0.95,
      minChildSize: 0.4,
      builder: (context, scroll) => ListView(
        controller: scroll,
        padding: const EdgeInsets.fromLTRB(M3eSpace.page, 0, M3eSpace.page, M3eSpace.xxl),
        children: [
          Text(s.tr('appearance'), style: tt.headlineSmall),
          const SizedBox(height: M3eSpace.xs),
          Text(s.tr('appearance_hint'), style: tt.bodyMedium?.copyWith(color: cs.onSurfaceVariant)),
          M3eSectionHeader(s.tr('colour'), padding: const EdgeInsets.only(top: M3eSpace.xl, bottom: M3eSpace.md)),
          Wrap(
            spacing: M3eSpace.md,
            runSpacing: M3eSpace.md,
            children: [
              for (final e in kM3ePresets.entries)
                _Swatch(
                  color: e.value,
                  label: s.tr('preset_${e.key}'),
                  selected: e.value.toARGB32() == t.seed.toARGB32(),
                  onTap: () => set(t.copyWith(seed: e.value)),
                ),
            ],
          ),
          M3eSectionHeader(s.tr('colour_style'), padding: const EdgeInsets.only(top: M3eSpace.xl, bottom: M3eSpace.md)),
          SizedBox(
            height: 112,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: kM3eSchemes.length,
              separatorBuilder: (_, _) => const SizedBox(width: M3eSpace.md),
              itemBuilder: (context, i) {
                final name = kM3eSchemes[i];
                final preview = NoemtM3e.scheme(t.copyWith(scheme: name), dark ? Brightness.dark : Brightness.light);
                return _SchemeCard(
                  scheme: preview,
                  label: s.tr('scheme_$name'),
                  selected: name == t.scheme,
                  onTap: () => set(t.copyWith(scheme: name)),
                );
              },
            ),
          ),
          M3eSectionHeader(s.tr('mode'), padding: const EdgeInsets.only(top: M3eSpace.xl, bottom: M3eSpace.md)),
          segmented<String>(kM3eModes, t.mode, (v) => s.tr('mode_$v'), (v) => set(t.copyWith(mode: v))),
          M3eSectionHeader(s.tr('contrast'), padding: const EdgeInsets.only(top: M3eSpace.xl, bottom: M3eSpace.md)),
          segmented<String>(kM3eContrasts, t.contrast, (v) => s.tr('contrast_$v'), (v) => set(t.copyWith(contrast: v))),
          M3eSectionHeader(s.tr('size'), padding: const EdgeInsets.only(top: M3eSpace.xl, bottom: M3eSpace.sm)),
          Row(
            children: [
              Icon(Icons.text_decrease_rounded, color: cs.onSurfaceVariant),
              Expanded(
                child: Slider(
                  value: kM3eScales.indexOf(t.scale).toDouble().clamp(0, kM3eScales.length - 1),
                  min: 0,
                  max: (kM3eScales.length - 1).toDouble(),
                  divisions: kM3eScales.length - 1,
                  label: s.tr('scale_${t.scale}'),
                  semanticFormatterCallback: (v) => s.tr('scale_${kM3eScales[v.round()]}'),
                  onChanged: (v) {
                    final next = kM3eScales[v.round()];
                    if (next != t.scale) set(t.copyWith(scale: next));
                  },
                ),
              ),
              Icon(Icons.text_increase_rounded, color: cs.onSurfaceVariant),
            ],
          ),
          Center(child: Text(s.tr('scale_${t.scale}'), style: tt.labelLarge?.copyWith(color: cs.onSurfaceVariant))),
        ],
      ),
    );
  }
}

class _Swatch extends StatelessWidget {
  const _Swatch({required this.color, required this.label, required this.selected, required this.onTap});
  final Color color;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final on = ThemeData.estimateBrightnessForColor(color) == Brightness.dark ? Colors.white : Colors.black;
    return Semantics(
      button: true,
      selected: selected,
      label: label,
      child: Tooltip(
        message: label,
        child: InkWell(
          onTap: onTap,
          customBorder: const CircleBorder(),
          child: AnimatedContainer(
            duration: M3eMotion.of(context, M3eMotion.fast),
            curve: M3eMotion.emphasized,
            width: 52,
            height: 52,
            padding: const EdgeInsets.all(3),
            decoration: ShapeDecoration(
              shape: selected
                  ? M3eShapeBorder(M3eShapeSpec.cookie9, side: BorderSide(color: cs.primary, width: 2))
                  : CircleBorder(side: BorderSide(color: cs.outlineVariant)),
            ),
            child: DecoratedBox(
              decoration: ShapeDecoration(
                color: color,
                shape: selected ? const M3eShapeBorder(M3eShapeSpec.cookie9) : const CircleBorder(),
              ),
              child: selected ? Icon(Icons.check_rounded, color: on, size: 22) : null,
            ),
          ),
        ),
      ),
    );
  }
}

class _SchemeCard extends StatelessWidget {
  const _SchemeCard({required this.scheme, required this.label, required this.selected, required this.onTap});
  final ColorScheme scheme;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Semantics(
      button: true,
      selected: selected,
      label: label,
      excludeSemantics: true,
      child: Material(
        color: selected ? cs.secondaryContainer : cs.surfaceContainerHigh,
        shape: RoundedRectangleBorder(
          borderRadius: M3eShape.all(selected ? M3eShape.extraLarge : M3eShape.large),
          side: selected ? BorderSide(color: cs.primary, width: 2) : BorderSide.none,
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: SizedBox(
            width: 96,
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                SizedBox(
                  width: 52,
                  height: 52,
                  child: ClipOval(
                    child: Column(
                      children: [
                        Expanded(child: ColoredBox(color: scheme.primary, child: const SizedBox.expand())),
                        Expanded(
                          child: Row(
                            children: [
                              Expanded(child: ColoredBox(color: scheme.secondaryContainer, child: const SizedBox.expand())),
                              Expanded(child: ColoredBox(color: scheme.tertiary, child: const SizedBox.expand())),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: M3eSpace.sm),
                Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.labelMedium?.copyWith(
                    color: selected ? cs.onSecondaryContainer : cs.onSurfaceVariant,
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
