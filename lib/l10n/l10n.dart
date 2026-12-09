import 'package:material_ui/material_ui.dart';

import 'app_strings.dart';

/// Provides the active [AppStrings] to the widget tree.
class L10n extends InheritedWidget {
  const L10n({super.key, required this.strings, required super.child});
  final AppStrings strings;

  static AppStrings of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<L10n>()?.strings ?? AppStrings.forLocale(Localizations.maybeLocaleOf(context));

  @override
  bool updateShouldNotify(L10n oldWidget) => oldWidget.strings.lang != strings.lang;
}

extension L10nContext on BuildContext {
  AppStrings get s => L10n.of(this);
}
