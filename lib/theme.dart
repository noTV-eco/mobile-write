import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// Spacing scale (4dp grid).
abstract final class Space {
  static const double xxs = 2;
  static const double xs = 4;
  static const double sm = 8;
  static const double md = 12;
  static const double lg = 16;
  static const double xl = 24;
  static const double xxl = 32;
}

abstract final class Radii {
  static const double xs = 6;
  static const double sm = 10;
  static const double md = 14;
  static const double lg = 20;
  static const double xl = 28;
}

abstract final class Motion {
  static const Duration fast = Duration(milliseconds: 150);
  static const Duration medium = Duration(milliseconds: 250);
  static const Duration slow = Duration(milliseconds: 400);
  static const Curve curve = Curves.easeOutCubic;
}

/// Layout breakpoints (logical px).
abstract final class Breakpoints {
  static const double tablet = 720;
  static const double split = 1000;
}

/// Desk colour behind pages in the editor.
class DeskColors extends ThemeExtension<DeskColors> {
  const DeskColors({required this.desk, required this.paperDefault});
  final Color desk;
  final String paperDefault;

  @override
  DeskColors copyWith({Color? desk, String? paperDefault}) =>
      DeskColors(desk: desk ?? this.desk, paperDefault: paperDefault ?? this.paperDefault);

  @override
  DeskColors lerp(ThemeExtension<DeskColors>? other, double t) {
    if (other is! DeskColors) return this;
    return DeskColors(desk: Color.lerp(desk, other.desk, t)!, paperDefault: t < 0.5 ? paperDefault : other.paperDefault);
  }
}

class NoemtTheme {
  static const Color bgDark = Color(0xFF0E1015);
  static const Color panelDark = Color(0xFF161920);
  static const Color lineDark = Color(0xFF272B35);
  static const Color accent = Color(0xFFFF3B55);

  static const Color bgLight = Color(0xFFF4F5F7);
  static const Color panelLight = Color(0xFFFFFFFF);
  static const Color lineLight = Color(0xFFE1E3E8);

  static const Color bgPaper = Color(0xFFF3EDE1);
  static const Color panelPaper = Color(0xFFFBF7EE);
  static const Color linePaper = Color(0xFFE2D8C5);

  static const Color success = Color(0xFF22A35A);
  static const Color warning = Color(0xFFE08A00);
  static const double minTap = 48;

  static final ThemeData _light = _build(Brightness.light);
  static final ThemeData _dark = _build(Brightness.dark);
  static final ThemeData _paper = _build(Brightness.light, paper: true);
  static ThemeData light() => _light;
  static ThemeData dark() => _dark;
  static ThemeData paper() => _paper;

  static ThemeData _build(Brightness brightness, {bool paper = false}) {
    final dark = brightness == Brightness.dark;
    final bg = paper ? bgPaper : (dark ? bgDark : bgLight);
    final panel = paper ? panelPaper : (dark ? panelDark : panelLight);
    final line = paper ? linePaper : (dark ? lineDark : lineLight);
    final inverse = dark ? const Color(0xFFE9EAEE) : const Color(0xFF1E2129);
    final onInverse = dark ? const Color(0xFF14161B) : Colors.white;
    final scheme = ColorScheme.fromSeed(
      seedColor: accent,
      brightness: brightness,
      primary: dark ? const Color(0xFFFF5A70) : const Color(0xFFD81E3A),
      onPrimary: Colors.white,
      surface: panel,
      outlineVariant: line,
      inverseSurface: inverse,
      onInverseSurface: onInverse,
    );
    final base = ThemeData(
      useMaterial3: true,
      brightness: brightness,
      colorScheme: scheme,
      scaffoldBackgroundColor: bg,
      canvasColor: bg,
      materialTapTargetSize: MaterialTapTargetSize.padded,
    );
    final text = base.textTheme.copyWith(
      headlineSmall: base.textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w700, letterSpacing: -0.2),
      titleLarge: base.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700, letterSpacing: -0.1),
      titleMedium: base.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w600),
      titleSmall: base.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w600),
    );
    final overlay = (dark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark).copyWith(
      statusBarColor: Colors.transparent,
      systemNavigationBarColor: Colors.transparent,
      systemNavigationBarContrastEnforced: false,
    );
    final inputBorder = OutlineInputBorder(borderRadius: BorderRadius.circular(Radii.sm), borderSide: BorderSide(color: line));
    final indicator = scheme.primary.withValues(alpha: dark ? 0.22 : 0.14);
    return base.copyWith(
      textTheme: text,
      extensions: [
        DeskColors(
          desk: paper ? const Color(0xFFE6DDCB) : (dark ? const Color(0xFF07080B) : const Color(0xFFE8EAEE)),
          paperDefault: paper ? '#FBF6EA' : '#FFFFFF',
        ),
      ],
      appBarTheme: AppBarTheme(
        backgroundColor: bg,
        surfaceTintColor: Colors.transparent,
        foregroundColor: scheme.onSurface,
        elevation: 0,
        scrolledUnderElevation: 1,
        centerTitle: false,
        titleTextStyle: text.titleLarge?.copyWith(color: scheme.onSurface),
        systemOverlayStyle: overlay,
      ),
      cardTheme: CardThemeData(
        color: panel,
        elevation: 0,
        margin: EdgeInsets.zero,
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(Radii.md), side: BorderSide(color: line)),
      ),
      listTileTheme: ListTileThemeData(
        contentPadding: const EdgeInsets.symmetric(horizontal: Space.lg),
        iconColor: scheme.onSurfaceVariant,
        selectedColor: scheme.primary,
        selectedTileColor: scheme.primary.withValues(alpha: 0.08),
        minVerticalPadding: 10,
      ),
      dividerTheme: DividerThemeData(color: line, thickness: 1, space: 1),
      navigationRailTheme: NavigationRailThemeData(
        backgroundColor: panel,
        indicatorColor: indicator,
        selectedIconTheme: IconThemeData(color: scheme.primary),
        unselectedIconTheme: IconThemeData(color: scheme.onSurfaceVariant),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: panel,
        surfaceTintColor: Colors.transparent,
        modalBackgroundColor: panel,
        showDragHandle: true,
        dragHandleColor: scheme.onSurfaceVariant.withValues(alpha: 0.4),
        shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(Radii.xl))),
        clipBehavior: Clip.antiAlias,
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: panel,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(Radii.lg)),
        titleTextStyle: text.titleLarge?.copyWith(color: scheme.onSurface),
      ),
      popupMenuTheme: PopupMenuThemeData(
        color: panel,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(Radii.md), side: BorderSide(color: line)),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: inverse,
        contentTextStyle: text.bodyMedium?.copyWith(color: onInverse),
        actionTextColor: dark ? const Color(0xFFD81E3A) : const Color(0xFFFF7A8C),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(Radii.sm)),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: paper ? const Color(0xFFF7F1E4) : (dark ? const Color(0xFF1C2029) : const Color(0xFFF7F8FA)),
        contentPadding: const EdgeInsets.symmetric(horizontal: Space.lg, vertical: 14),
        border: inputBorder,
        enabledBorder: inputBorder,
        disabledBorder: inputBorder,
        focusedBorder: inputBorder.copyWith(borderSide: BorderSide(color: scheme.primary, width: 2)),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          minimumSize: const Size(64, minTap),
          padding: const EdgeInsets.symmetric(horizontal: Space.xl),
          textStyle: text.labelLarge?.copyWith(fontWeight: FontWeight.w700),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(Radii.sm)),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(64, minTap),
          padding: const EdgeInsets.symmetric(horizontal: Space.lg),
          side: BorderSide(color: line),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(Radii.sm)),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          minimumSize: const Size(48, minTap),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(Radii.sm)),
        ),
      ),
      chipTheme: base.chipTheme.copyWith(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(Radii.lg)),
        side: BorderSide(color: line),
        selectedColor: indicator,
        checkmarkColor: scheme.primary,
      ),
      sliderTheme: SliderThemeData(
        trackHeight: 4,
        activeTrackColor: scheme.primary,
        inactiveTrackColor: scheme.onSurface.withValues(alpha: 0.14),
        thumbColor: scheme.primary,
        overlayColor: scheme.primary.withValues(alpha: 0.12),
      ),
      progressIndicatorTheme: ProgressIndicatorThemeData(color: scheme.primary, linearTrackColor: scheme.onSurface.withValues(alpha: 0.1)),
      tooltipTheme: TooltipThemeData(
        waitDuration: const Duration(milliseconds: 400),
        decoration: BoxDecoration(color: inverse, borderRadius: BorderRadius.circular(Radii.xs)),
        textStyle: text.bodySmall?.copyWith(color: onInverse),
      ),
      pageTransitionsTheme: PageTransitionsTheme(
        builders: {...const PageTransitionsTheme().builders, TargetPlatform.android: const PredictiveBackPageTransitionsBuilder()},
      ),
    );
  }
}

extension ThemeX on BuildContext {
  Color get desk => Theme.of(this).extension<DeskColors>()?.desk ?? const Color(0xFFE8EAEE);
}
