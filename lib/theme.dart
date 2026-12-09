// Clean and flat: white and neutral grey surfaces, one ink-navy accent for
// actions and selection, highlighter yellow only for the active tool and
// highlights. The system font at normal weights. Solid cloth colours on the
// notebook covers are the only other colour in the app.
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

/// One modest radius family.
abstract final class Radii {
  static const double sm = 8;
  static const double md = 10;
  static const double lg = 12;
  static const double pill = 999;
}

abstract final class Motion {
  static const Duration fast = Duration(milliseconds: 150);
  static const Duration medium = Duration(milliseconds: 250);
  static const Curve curve = Curves.easeOutCubic;
}

/// Layout breakpoints (logical px).
abstract final class Breakpoints {
  static const double tablet = 720;
  static const double split = 1000;
}

/// Colours the Material scheme has no slot for.
class WritePalette extends ThemeExtension<WritePalette> {
  const WritePalette({required this.desk, required this.paperDefault, required this.highlight, required this.onHighlight});

  /// Behind pages in the editor.
  final Color desk;

  /// Default paper colour for new notebooks (hex, stored in documents).
  final String paperDefault;

  /// Highlighter yellow: the active tool and highlights, nothing else.
  final Color highlight;
  final Color onHighlight;

  @override
  WritePalette copyWith({Color? desk, String? paperDefault, Color? highlight, Color? onHighlight}) => WritePalette(
    desk: desk ?? this.desk,
    paperDefault: paperDefault ?? this.paperDefault,
    highlight: highlight ?? this.highlight,
    onHighlight: onHighlight ?? this.onHighlight,
  );

  @override
  WritePalette lerp(ThemeExtension<WritePalette>? other, double t) {
    if (other is! WritePalette) return this;
    return WritePalette(
      desk: Color.lerp(desk, other.desk, t)!,
      paperDefault: t < 0.5 ? paperDefault : other.paperDefault,
      highlight: Color.lerp(highlight, other.highlight, t)!,
      onHighlight: Color.lerp(onHighlight, other.onHighlight, t)!,
    );
  }
}

class _Look {
  const _Look({
    required this.brightness,
    required this.ground,
    required this.surface,
    required this.sunken,
    required this.text,
    required this.textSoft,
    required this.line,
    required this.lineStrong,
    required this.accent,
    required this.onAccent,
    required this.accentSoft,
    required this.highlight,
    required this.error,
    required this.onError,
    required this.errorSoft,
    required this.desk,
    required this.paperDefault,
  });
  final Brightness brightness;
  final Color ground, surface, sunken, text, textSoft, line, lineStrong, accent, onAccent, accentSoft, highlight, error, onError, errorSoft, desk;
  final String paperDefault;
}

class NoemtTheme {
  static const Color success = Color(0xFF2E7D4F);
  static const double minTap = 48;

  /// Bookmark ribbon on favourite covers.
  static const Color ribbon = Color(0xFFC0392B);

  static const _light = _Look(
    brightness: Brightness.light,
    ground: Color(0xFFF7F8FA),
    surface: Color(0xFFFFFFFF),
    sunken: Color(0xFFEFF1F4),
    text: Color(0xFF1A1C20),
    textSoft: Color(0xFF5E6470),
    line: Color(0xFFE3E6EA),
    lineStrong: Color(0xFFC9CED6),
    accent: Color(0xFF1F3B70),
    onAccent: Color(0xFFFFFFFF),
    accentSoft: Color(0xFFE4EAF4),
    highlight: Color(0xFFF5DC5A),
    error: Color(0xFFB3261E),
    onError: Color(0xFFFFFFFF),
    errorSoft: Color(0xFFF9DEDC),
    desk: Color(0xFFECEEF1),
    paperDefault: '#FFFFFF',
  );

  // Low-glare light variant: neutral grey ground and slightly toned pages.
  static const _paperLook = _Look(
    brightness: Brightness.light,
    ground: Color(0xFFF1F2F4),
    surface: Color(0xFFF9F9FA),
    sunken: Color(0xFFE7E9EC),
    text: Color(0xFF1C1E22),
    textSoft: Color(0xFF5A606B),
    line: Color(0xFFDDE0E4),
    lineStrong: Color(0xFFC4C9D0),
    accent: Color(0xFF1F3B70),
    onAccent: Color(0xFFFFFFFF),
    accentSoft: Color(0xFFDFE5F0),
    highlight: Color(0xFFF2D856),
    error: Color(0xFFB3261E),
    onError: Color(0xFFFFFFFF),
    errorSoft: Color(0xFFF5DAD8),
    desk: Color(0xFFE4E6E9),
    paperDefault: '#F6F6F4',
  );

  static const _darkLook = _Look(
    brightness: Brightness.dark,
    ground: Color(0xFF161618),
    surface: Color(0xFF222225),
    sunken: Color(0xFF2B2B2F),
    text: Color(0xFFEDEDF0),
    textSoft: Color(0xFFA4A6AD),
    line: Color(0xFF36373C),
    lineStrong: Color(0xFF4A4B51),
    accent: Color(0xFFA9C1EE),
    onAccent: Color(0xFF10213F),
    accentSoft: Color(0xFF2A3447),
    highlight: Color(0xFFE3CF68),
    error: Color(0xFFF2B8B5),
    onError: Color(0xFF601410),
    errorSoft: Color(0xFF4A2725),
    desk: Color(0xFF111113),
    paperDefault: '#FFFFFF',
  );

  static final ThemeData _lightTheme = _build(_light);
  static final ThemeData _darkTheme = _build(_darkLook);
  static final ThemeData _paperTheme = _build(_paperLook);
  static ThemeData light() => _lightTheme;
  static ThemeData dark() => _darkTheme;
  static ThemeData paper() => _paperTheme;

  static TextStyle _t(double size, FontWeight w, [double h = 1.3]) => TextStyle(fontSize: size, fontWeight: w, height: h, letterSpacing: 0);

  static ThemeData _build(_Look t) {
    final dark = t.brightness == Brightness.dark;
    final scheme = ColorScheme(
      brightness: t.brightness,
      primary: t.accent,
      onPrimary: t.onAccent,
      primaryContainer: t.accentSoft,
      onPrimaryContainer: t.text,
      secondary: t.textSoft,
      onSecondary: t.surface,
      secondaryContainer: t.sunken,
      onSecondaryContainer: t.text,
      tertiary: t.accent,
      onTertiary: t.onAccent,
      error: t.error,
      onError: t.onError,
      errorContainer: t.errorSoft,
      onErrorContainer: dark ? const Color(0xFFF9DEDC) : const Color(0xFF5C1712),
      surface: t.ground,
      onSurface: t.text,
      onSurfaceVariant: t.textSoft,
      surfaceContainerLowest: t.surface,
      surfaceContainerLow: t.surface,
      surfaceContainer: t.surface,
      surfaceContainerHigh: t.sunken,
      surfaceContainerHighest: t.sunken,
      surfaceTint: Colors.transparent,
      outline: t.lineStrong,
      outlineVariant: t.line,
      shadow: Colors.black,
      scrim: Colors.black,
      inverseSurface: t.text,
      onInverseSurface: t.ground,
      inversePrimary: dark ? const Color(0xFF1F3B70) : const Color(0xFFA9C1EE),
    );
    final base = ThemeData(
      useMaterial3: true,
      brightness: t.brightness,
      colorScheme: scheme,
      scaffoldBackgroundColor: t.ground,
      canvasColor: t.ground,
      materialTapTargetSize: MaterialTapTargetSize.padded,
      splashFactory: InkRipple.splashFactory,
    );
    // Modest scale: 12 / 14 / 16 / 20 / 28, weights 400 / 500 / 600.
    // Merged into the platform typography so the family stays the system font
    // (Roboto on Android, SF on iOS).
    final b = base.textTheme;
    final text = b
        .copyWith(
          displaySmall: b.displaySmall?.merge(_t(28, FontWeight.w600, 1.2)),
          headlineLarge: b.headlineLarge?.merge(_t(28, FontWeight.w600, 1.2)),
          headlineMedium: b.headlineMedium?.merge(_t(28, FontWeight.w600, 1.2)),
          headlineSmall: b.headlineSmall?.merge(_t(20, FontWeight.w600, 1.25)),
          titleLarge: b.titleLarge?.merge(_t(20, FontWeight.w600, 1.25)),
          titleMedium: b.titleMedium?.merge(_t(16, FontWeight.w600, 1.3)),
          titleSmall: b.titleSmall?.merge(_t(14, FontWeight.w600, 1.3)),
          bodyLarge: b.bodyLarge?.merge(_t(16, FontWeight.w400, 1.45)),
          bodyMedium: b.bodyMedium?.merge(_t(14, FontWeight.w400, 1.4)),
          bodySmall: b.bodySmall?.merge(_t(12, FontWeight.w400, 1.35)),
          labelLarge: b.labelLarge?.merge(_t(14, FontWeight.w500, 1.2)),
          labelMedium: b.labelMedium?.merge(_t(12, FontWeight.w500, 1.2)),
          labelSmall: b.labelSmall?.merge(_t(12, FontWeight.w500, 1.2)),
        )
        .apply(bodyColor: t.text, displayColor: t.text);
    final overlay = (dark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark).copyWith(
      statusBarColor: Colors.transparent,
      systemNavigationBarColor: Colors.transparent,
      systemNavigationBarContrastEnforced: false,
    );
    final fieldBorder = OutlineInputBorder(
      borderRadius: BorderRadius.circular(Radii.md),
      borderSide: BorderSide(color: t.line),
    );
    final rounded = RoundedRectangleBorder(borderRadius: BorderRadius.circular(Radii.md));
    const pill = StadiumBorder();
    WidgetStateProperty<Color?> selectedOr(Color on, Color? off) => WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? on : off);
    return base.copyWith(
      textTheme: text,
      primaryTextTheme: text,
      extensions: [WritePalette(desk: t.desk, paperDefault: t.paperDefault, highlight: t.highlight, onHighlight: const Color(0xFF1A1C20))],
      iconTheme: IconThemeData(color: t.text, size: 22),
      appBarTheme: AppBarTheme(
        backgroundColor: t.ground,
        surfaceTintColor: Colors.transparent,
        foregroundColor: t.text,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        titleTextStyle: text.titleLarge?.copyWith(color: t.text),
        systemOverlayStyle: overlay,
      ),
      cardTheme: CardThemeData(color: t.surface, elevation: 0, margin: EdgeInsets.zero, shape: rounded),
      listTileTheme: ListTileThemeData(
        contentPadding: const EdgeInsets.symmetric(horizontal: Space.lg),
        iconColor: t.textSoft,
        selectedColor: t.accent,
        selectedTileColor: t.accentSoft,
        minVerticalPadding: 10,
        shape: const RoundedRectangleBorder(),
        titleTextStyle: text.bodyLarge?.copyWith(color: t.text),
        subtitleTextStyle: text.bodyMedium?.copyWith(color: t.textSoft),
      ),
      dividerTheme: DividerThemeData(color: t.line, thickness: 1, space: 1),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: t.surface,
        surfaceTintColor: Colors.transparent,
        modalBackgroundColor: t.surface,
        modalBarrierColor: Colors.black.withValues(alpha: dark ? 0.55 : 0.32),
        showDragHandle: true,
        dragHandleColor: t.lineStrong,
        dragHandleSize: const Size(32, 4),
        elevation: 1,
        modalElevation: 1,
        shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(Radii.lg))),
        clipBehavior: Clip.antiAlias,
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: t.surface,
        surfaceTintColor: Colors.transparent,
        elevation: 2,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(Radii.lg)),
        titleTextStyle: text.titleLarge?.copyWith(color: t.text),
        contentTextStyle: text.bodyMedium?.copyWith(color: t.textSoft),
      ),
      popupMenuTheme: PopupMenuThemeData(
        color: t.surface,
        surfaceTintColor: Colors.transparent,
        elevation: 3,
        shadowColor: Colors.black.withValues(alpha: dark ? 0.6 : 0.25),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(Radii.md),
          side: BorderSide(color: t.line),
        ),
        textStyle: text.bodyLarge?.copyWith(color: t.text),
        labelTextStyle: WidgetStatePropertyAll(text.bodyLarge?.copyWith(color: t.text)),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: dark ? const Color(0xFFEDEDF0) : const Color(0xFF26282D),
        contentTextStyle: text.bodyMedium?.copyWith(color: dark ? const Color(0xFF1A1C20) : const Color(0xFFF2F3F5)),
        actionTextColor: dark ? const Color(0xFF1F3B70) : const Color(0xFFA9C1EE),
        elevation: 0,
        shape: rounded,
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: t.surface,
        contentPadding: const EdgeInsets.symmetric(horizontal: Space.lg, vertical: 14),
        border: fieldBorder,
        enabledBorder: fieldBorder,
        disabledBorder: fieldBorder,
        focusedBorder: fieldBorder.copyWith(borderSide: BorderSide(color: t.accent, width: 1.5)),
        errorBorder: fieldBorder.copyWith(borderSide: BorderSide(color: t.error)),
        focusedErrorBorder: fieldBorder.copyWith(borderSide: BorderSide(color: t.error, width: 1.5)),
        labelStyle: text.bodyLarge?.copyWith(color: t.textSoft),
        floatingLabelStyle: text.bodyMedium?.copyWith(color: t.accent),
        hintStyle: text.bodyLarge?.copyWith(color: t.textSoft),
        prefixIconColor: t.textSoft,
        suffixIconColor: t.textSoft,
      ),
      textSelectionTheme: TextSelectionThemeData(
        cursorColor: t.accent,
        selectionColor: t.highlight.withValues(alpha: dark ? 0.4 : 0.6),
        selectionHandleColor: t.accent,
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: t.accent,
          foregroundColor: t.onAccent,
          disabledBackgroundColor: t.sunken,
          disabledForegroundColor: t.textSoft,
          minimumSize: const Size(64, minTap),
          padding: const EdgeInsets.symmetric(horizontal: Space.xl - 4),
          textStyle: text.labelLarge?.copyWith(fontSize: 15),
          shape: pill,
          elevation: 0,
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(64, minTap),
          padding: const EdgeInsets.symmetric(horizontal: Space.lg),
          foregroundColor: t.text,
          textStyle: text.labelLarge,
          side: BorderSide(color: t.lineStrong),
          shape: pill,
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(minimumSize: const Size(48, minTap), foregroundColor: t.accent, textStyle: text.labelLarge, shape: pill),
      ),
      iconButtonTheme: IconButtonThemeData(style: IconButton.styleFrom(foregroundColor: t.text)),
      floatingActionButtonTheme: FloatingActionButtonThemeData(
        backgroundColor: t.accent,
        foregroundColor: t.onAccent,
        elevation: 0,
        focusElevation: 0,
        hoverElevation: 0,
        highlightElevation: 0,
        shape: pill,
      ),
      chipTheme: ChipThemeData(
        shape: pill,
        side: WidgetStateBorderSide.resolveWith((s) => BorderSide(color: s.contains(WidgetState.selected) ? t.accent : t.line)),
        backgroundColor: t.surface,
        selectedColor: t.accentSoft,
        checkmarkColor: t.accent,
        showCheckmark: false,
        labelStyle: text.labelLarge?.copyWith(color: WidgetStateColor.resolveWith((s) => s.contains(WidgetState.selected) ? t.accent : t.text)),
        padding: const EdgeInsets.symmetric(horizontal: Space.xs, vertical: Space.xs),
      ),
      segmentedButtonTheme: SegmentedButtonThemeData(
        style: SegmentedButton.styleFrom(
          selectedBackgroundColor: t.accentSoft,
          selectedForegroundColor: t.text,
          foregroundColor: t.text,
          side: BorderSide(color: t.line),
          textStyle: text.labelLarge,
          shape: pill,
        ),
      ),
      switchTheme: SwitchThemeData(
        thumbColor: selectedOr(t.onAccent, t.lineStrong),
        trackColor: selectedOr(t.accent, t.sunken),
        trackOutlineColor: selectedOr(Colors.transparent, t.lineStrong),
      ),
      sliderTheme: SliderThemeData(
        trackHeight: 4,
        activeTrackColor: t.accent,
        inactiveTrackColor: t.line,
        thumbColor: t.accent,
        overlayColor: t.accent.withValues(alpha: 0.12),
        valueIndicatorColor: t.accent,
        valueIndicatorTextStyle: text.labelMedium?.copyWith(color: t.onAccent),
      ),
      progressIndicatorTheme: ProgressIndicatorThemeData(
        color: t.accent,
        linearTrackColor: t.line,
        circularTrackColor: Colors.transparent,
        refreshBackgroundColor: t.surface,
      ),
      tooltipTheme: TooltipThemeData(
        waitDuration: const Duration(milliseconds: 400),
        decoration: BoxDecoration(color: dark ? const Color(0xFFEDEDF0) : const Color(0xFF26282D), borderRadius: BorderRadius.circular(Radii.sm)),
        textStyle: text.bodySmall?.copyWith(color: dark ? const Color(0xFF1A1C20) : const Color(0xFFF2F3F5)),
      ),
      drawerTheme: DrawerThemeData(backgroundColor: t.surface, surfaceTintColor: Colors.transparent, shape: const RoundedRectangleBorder()),
      pageTransitionsTheme: PageTransitionsTheme(
        builders: {...const PageTransitionsTheme().builders, TargetPlatform.android: const PredictiveBackPageTransitionsBuilder()},
      ),
    );
  }
}

extension ThemeX on BuildContext {
  WritePalette get palette => Theme.of(this).extension<WritePalette>() ?? NoemtTheme.light().extension<WritePalette>()!;
  Color get desk => palette.desk;
}
