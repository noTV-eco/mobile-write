// Shared M3E building blocks: state views (loading / empty / error / offline), segmented list groups,
// section headers, an adaptive navigation scaffold (bar -> rail -> extended rail) and haptics.
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'm3e_strings.dart';
import 'shapes.dart';
import 'tokens.dart';

enum M3eStateKind { loading, empty, error, offline }

/// Full-area state with an expressive shape, a title, an optional message and an action.
class M3eStateView extends StatelessWidget {
  const M3eStateView({
    super.key,
    required this.kind,
    this.title,
    this.message,
    this.icon,
    this.actionLabel,
    this.onAction,
    this.compact = false,
  });

  const M3eStateView.loading({Key? key, String? title}) : this(key: key, kind: M3eStateKind.loading, title: title);

  final M3eStateKind kind;
  final String? title;
  final String? message;
  final IconData? icon;
  final String? actionLabel;

  /// For error/offline this defaults to "Try again".
  final VoidCallback? onAction;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final s = M3eStrings.of(context);
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    if (kind == M3eStateKind.loading) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            M3eLoadingIndicator(semanticsLabel: title ?? s.tr('loading')),
            if (title != null) ...[
              const SizedBox(height: M3eSpace.lg),
              Text(title!, style: tt.bodyLarge?.copyWith(color: cs.onSurfaceVariant)),
            ],
          ],
        ),
      );
    }
    final (IconData ic, Color bg, Color fg, String defTitle, M3eShapeSpec shape) = switch (kind) {
      M3eStateKind.error => (Icons.error_outline_rounded, cs.errorContainer, cs.onErrorContainer, s.tr('error_title'), M3eShapeSpec.sunny),
      M3eStateKind.offline => (Icons.cloud_off_rounded, cs.tertiaryContainer, cs.onTertiaryContainer, s.tr('offline_title'), M3eShapeSpec.cookie9),
      _ => (Icons.inbox_rounded, cs.secondaryContainer, cs.onSecondaryContainer, s.tr('empty_title'), M3eShapeSpec.flower),
    };
    final label = actionLabel ?? (onAction != null && kind != M3eStateKind.empty ? s.tr('retry') : null);
    final badge = compact ? 72.0 : 112.0;
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(M3eSpace.xl),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              M3eShapeAvatar(
                spec: shape,
                size: badge,
                background: bg,
                child: Icon(icon ?? ic, size: badge * 0.4, color: fg),
              ),
              SizedBox(height: compact ? M3eSpace.lg : M3eSpace.xl),
              Text(
                title ?? defTitle,
                textAlign: TextAlign.center,
                style: (compact ? tt.titleLarge : tt.headlineSmall)?.copyWith(color: cs.onSurface),
              ),
              if (message != null && message!.isNotEmpty) ...[
                const SizedBox(height: M3eSpace.sm),
                Text(message!, textAlign: TextAlign.center, style: tt.bodyLarge?.copyWith(color: cs.onSurfaceVariant)),
              ],
              if (label != null && onAction != null) ...[
                const SizedBox(height: M3eSpace.xl),
                FilledButton.tonal(onPressed: onAction, child: Text(label)),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// A thin banner for "offline, showing saved data" above content.
class M3eOfflineBanner extends StatelessWidget {
  const M3eOfflineBanner({super.key, this.message});
  final String? message;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final s = M3eStrings.of(context);
    return Semantics(
      liveRegion: true,
      child: Material(
        color: cs.tertiaryContainer,
        shape: const StadiumBorder(),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: M3eSpace.lg, vertical: M3eSpace.sm),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.cloud_off_rounded, size: 18, color: cs.onTertiaryContainer),
              const SizedBox(width: M3eSpace.sm),
              Flexible(
                child: Text(
                  message ?? s.tr('offline_title'),
                  style: Theme.of(context).textTheme.labelLarge?.copyWith(color: cs.onTertiaryContainer),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Section title above a group (sentence case, primary colour, emphasized title-small).
class M3eSectionHeader extends StatelessWidget {
  const M3eSectionHeader(this.text, {super.key, this.trailing, this.padding});
  final String text;
  final Widget? trailing;
  final EdgeInsetsGeometry? padding;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Padding(
      padding: padding ?? const EdgeInsets.fromLTRB(M3eSpace.page + 4, M3eSpace.xl, M3eSpace.page, M3eSpace.sm),
      child: Row(
        children: [
          Expanded(
            child: Semantics(
              header: true,
              child: Text(text, style: Theme.of(context).textTheme.titleSmall?.copyWith(color: cs.primary)),
            ),
          ),
          ?trailing,
        ],
      ),
    );
  }
}

/// M3E segmented list: items on tonal containers with 2 dp gaps, large outer and small inner corners.
class M3eListGroup extends StatelessWidget {
  const M3eListGroup({super.key, required this.children, this.color, this.margin});

  final List<Widget> children;
  final Color? color;
  final EdgeInsetsGeometry? margin;

  @override
  Widget build(BuildContext context) {
    final bg = color ?? Theme.of(context).colorScheme.surfaceContainer;
    final n = children.length;
    return Padding(
      padding: margin ?? const EdgeInsets.symmetric(horizontal: M3eSpace.page),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (var i = 0; i < n; i++) ...[
            if (i > 0) const SizedBox(height: M3eSpace.segmentGap),
            Material(
              color: bg,
              shape: RoundedRectangleBorder(borderRadius: M3eShape.segment(i, n, outer: M3eShape.largeIncreased)),
              clipBehavior: Clip.antiAlias,
              child: ListTileTheme.merge(shape: const RoundedRectangleBorder(), child: children[i]),
            ),
          ],
        ],
      ),
    );
  }
}

class M3eDestination {
  const M3eDestination({required this.icon, required this.selectedIcon, required this.label, this.badge});
  final IconData icon;
  final IconData selectedIcon;
  final String label;
  final String? badge;
}

/// Navigation suite: bottom bar on phones, rail on medium widths, labelled extended rail on expanded+.
class M3eNavigationScaffold extends StatelessWidget {
  const M3eNavigationScaffold({
    super.key,
    required this.destinations,
    required this.selectedIndex,
    required this.onSelected,
    required this.body,
    this.bottom,
    this.railLeading,
    this.floatingActionButton,
    this.appBar,
  });

  final List<M3eDestination> destinations;
  final int selectedIndex;
  final ValueChanged<int> onSelected;
  final Widget body;

  /// Extra widget above the bottom bar (e.g. a mini player); shown under the body on wide layouts.
  final Widget? bottom;
  final Widget? railLeading;
  final Widget? floatingActionButton;
  final PreferredSizeWidget? appBar;

  Widget _icon(IconData i, String? badge) => badge == null ? Icon(i) : Badge(label: Text(badge), child: Icon(i));

  @override
  Widget build(BuildContext context) {
    final size = WindowSize.of(context);
    void select(int i) {
      if (i != selectedIndex) M3eHaptics.selection();
      onSelected(i);
    }

    if (size.isCompact) {
      return Scaffold(
        appBar: appBar,
        body: body,
        floatingActionButton: floatingActionButton,
        bottomNavigationBar: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ?bottom,
            NavigationBar(
              selectedIndex: selectedIndex,
              onDestinationSelected: select,
              destinations: [
                for (final d in destinations)
                  NavigationDestination(
                    icon: _icon(d.icon, d.badge),
                    selectedIcon: _icon(d.selectedIcon, d.badge),
                    label: d.label,
                  ),
              ],
            ),
          ],
        ),
      );
    }
    final extended = size.atLeastExpanded;
    return Scaffold(
      appBar: appBar,
      floatingActionButton: floatingActionButton,
      body: SafeArea(
        bottom: false,
        right: false,
        child: Row(
          children: [
            NavigationRail(
              extended: extended,
              minExtendedWidth: 220,
              labelType: extended ? NavigationRailLabelType.none : NavigationRailLabelType.all,
              leading: railLeading,
              selectedIndex: selectedIndex,
              onDestinationSelected: select,
              destinations: [
                for (final d in destinations)
                  NavigationRailDestination(
                    icon: _icon(d.icon, d.badge),
                    selectedIcon: _icon(d.selectedIcon, d.badge),
                    label: Text(d.label),
                  ),
              ],
            ),
            Expanded(
              child: Column(
                children: [
                  Expanded(child: body),
                  ?bottom,
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Small haptic vocabulary used the same way in every app (like the iOS app).
abstract final class M3eHaptics {
  static void selection() => HapticFeedback.selectionClick();
  static void light() => HapticFeedback.lightImpact();
  static void medium() => HapticFeedback.mediumImpact();
  static void success() => HapticFeedback.mediumImpact();
  static void error() => HapticFeedback.heavyImpact();
}

/// Centres and limits content width on tablets (reading columns, forms, settings).
class M3eContentWidth extends StatelessWidget {
  const M3eContentWidth({super.key, required this.child, this.maxWidth});
  final Widget child;
  final double? maxWidth;

  @override
  Widget build(BuildContext context) {
    final w = maxWidth ?? WindowSize.of(context).contentMaxWidth;
    if (w == double.infinity) return child;
    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(constraints: BoxConstraints(maxWidth: w), child: child),
    );
  }
}
