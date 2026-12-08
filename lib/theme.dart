import 'package:material_ui/material_ui.dart';

class NoemtTheme {
  static const Color bgDark = Color(0xFF0E1015);
  static const Color panelDark = Color(0xFF161920);
  static const Color lineDark = Color(0xFF272B35);
  static const Color accent = Color(0xFFFF3B55);

  static const Color bgLight = Color(0xFFF4F5F7);
  static const Color panelLight = Color(0xFFFFFFFF);
  static const Color lineLight = Color(0xFFE1E3E8);

  static ThemeData light() {
    return ThemeData(
      useMaterial3: true,
      brightness: Brightness.light,
      scaffoldBackgroundColor: bgLight,
      colorScheme: ColorScheme.fromSeed(
        seedColor: accent,
        brightness: Brightness.light,
        surface: panelLight,
      ),
      cardTheme: CardThemeData(
        color: panelLight,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: const BorderSide(color: lineLight),
        ),
      ),
    );
  }

  static ThemeData dark() {
    return ThemeData(
      useMaterial3: true,
      brightness: Brightness.dark,
      scaffoldBackgroundColor: bgDark,
      colorScheme: ColorScheme.fromSeed(
        seedColor: accent,
        brightness: Brightness.dark,
        surface: panelDark,
      ),
      cardTheme: CardThemeData(
        color: panelDark,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: const BorderSide(color: lineDark),
        ),
      ),
    );
  }
}
