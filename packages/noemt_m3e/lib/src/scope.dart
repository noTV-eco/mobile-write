import 'package:material_ui/material_ui.dart';

import 'account_theme.dart';
import 'theme_builder.dart';
import 'theme_controller.dart';

/// Gives descendants the [AccountThemeController] (the appearance sheet uses it).
class AccountThemeScope extends InheritedNotifier<AccountThemeController> {
  const AccountThemeScope({super.key, required AccountThemeController controller, required super.child})
    : super(notifier: controller);

  static AccountThemeController? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<AccountThemeScope>()?.notifier;
}

typedef ThemedAppBuilder = Widget Function(BuildContext context, ThemeData light, ThemeData dark, ThemeMode mode);

/// Rebuilds the app when the account theme changes and hands it the light and dark M3E themes.
///
/// ```dart
/// AccountThemeBuilder(controller: theme, builder: (context, light, dark, mode) => MaterialApp(
///   theme: light, darkTheme: dark, themeMode: mode,
///   builder: (context, child) => M3eScale(factor: theme.effective.scaleFactor, child: child!),
///   ...));
/// ```
class AccountThemeBuilder extends StatelessWidget {
  const AccountThemeBuilder({super.key, required this.controller, required this.builder, this.seedOverride});

  final AccountThemeController controller;
  final ThemedAppBuilder builder;

  /// Optional seed that replaces the account seed (e.g. dynamic colour from album art).
  final Color? seedOverride;

  @override
  Widget build(BuildContext context) => AccountThemeScope(
    controller: controller,
    child: ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final t = controller.effective;
        return builder(
          context,
          NoemtM3e.theme(t, Brightness.light, seed: seedOverride),
          NoemtM3e.theme(t, Brightness.dark, seed: seedOverride),
          t.themeMode,
        );
      },
    ),
  );
}

/// Applies the account UI size on top of the system text size (never below the user's system setting * factor).
class M3eScale extends StatelessWidget {
  const M3eScale({super.key, required this.factor, required this.child});

  final double factor;
  final Widget child;

  /// For [MaterialApp.builder]: reads the factor from the nearest [AccountThemeScope].
  static Widget wrap(BuildContext context, Widget? child) {
    final c = AccountThemeScope.maybeOf(context);
    return M3eScale(factor: c?.effective.scaleFactor ?? 1, child: child ?? const SizedBox.shrink());
  }

  @override
  Widget build(BuildContext context) {
    if ((factor - 1).abs() < 0.01) return child;
    final mq = MediaQuery.of(context);
    final sys = mq.textScaler.scale(14) / 14;
    return MediaQuery(
      data: mq.copyWith(textScaler: TextScaler.linear((sys * factor).clamp(0.8, 3.0))),
      child: child,
    );
  }
}

/// Convenience: the current account theme (or the fallback outside a scope).
AccountTheme accountThemeOf(BuildContext context) =>
    AccountThemeScope.maybeOf(context)?.effective ?? AccountTheme.fallback;
