// "Paper and ink": warm paper surfaces, ink-green text, a deep teal accent and
// a serif display face. Three looks share one builder: light (studio paper),
// paper (warmer, cream) and dark (night ink).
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

  /// The "dog-ear" shape of primary actions: one corner folded tight.
  static const BorderRadius dogEar = BorderRadius.only(
    topLeft: Radius.circular(18),
    topRight: Radius.circular(5),
    bottomLeft: Radius.circular(18),
    bottomRight: Radius.circular(18),
  );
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

/// Serif display face. Android maps `serif` to Noto Serif; iOS falls back to Georgia/Times.
const String serifFamily = 'serif';
const List<String> serifFallback = ['Noto Serif', 'Georgia', 'Times New Roman', 'DejaVu Serif'];

/// Paper-specific colours that the Material scheme has no slot for.
class WritePalette extends ThemeExtension<WritePalette> {
  const WritePalette({
    required this.desk,
    required this.paperDefault,
    required this.sheet,
    required this.rule,
    required this.ochre,
    required this.shadow,
  });

  /// Behind pages in the editor.
  final Color desk;

  /// Default paper colour for new notebooks (hex, stored in documents).
  final String paperDefault;

  /// Page-like surface (cover labels, previews).
  final Color sheet;

  /// Ruled-line colour used for decoration.
  final Color rule;

  /// Favourites and highlights.
  final Color ochre;

  /// Warm shadow colour.
  final Color shadow;

  /// Soft, warm shadow used instead of Material elevation.
  List<BoxShadow> lift([double level = 1]) => [
    BoxShadow(color: shadow.withValues(alpha: 0.10 * level), blurRadius: 3 * level, offset: Offset(0, 1 * level)),
    BoxShadow(color: shadow.withValues(alpha: 0.10 * level), blurRadius: 14 * level, offset: Offset(0, 6 * level)),
  ];

  @override
  WritePalette copyWith({Color? desk, String? paperDefault, Color? sheet, Color? rule, Color? ochre, Color? shadow}) => WritePalette(
    desk: desk ?? this.desk,
    paperDefault: paperDefault ?? this.paperDefault,
    sheet: sheet ?? this.sheet,
    rule: rule ?? this.rule,
    ochre: ochre ?? this.ochre,
    shadow: shadow ?? this.shadow,
  );

  @override
  WritePalette lerp(ThemeExtension<WritePalette>? other, double t) {
    if (other is! WritePalette) return this;
    return WritePalette(
      desk: Color.lerp(desk, other.desk, t)!,
      paperDefault: t < 0.5 ? paperDefault : other.paperDefault,
      sheet: Color.lerp(sheet, other.sheet, t)!,
      rule: Color.lerp(rule, other.rule, t)!,
      ochre: Color.lerp(ochre, other.ochre, t)!,
      shadow: Color.lerp(shadow, other.shadow, t)!,
    );
  }
}

class _Tones {
  const _Tones({
    required this.bg,
    required this.surface,
    required this.lowest,
    required this.low,
    required this.container,
    required this.high,
    required this.highest,
    required this.ink,
    required this.inkSoft,
    required this.outline,
    required this.line,
    required this.primary,
    required this.onPrimary,
    required this.primaryContainer,
    required this.onPrimaryContainer,
    required this.secondary,
    required this.onSecondary,
    required this.secondaryContainer,
    required this.onSecondaryContainer,
    required this.error,
    required this.onError,
    required this.errorContainer,
    required this.onErrorContainer,
    required this.inverse,
    required this.onInverse,
    required this.inversePrimary,
    required this.desk,
    required this.sheet,
    required this.shadow,
    required this.paperDefault,
  });
  final Color bg, surface, lowest, low, container, high, highest, ink, inkSoft, outline, line;
  final Color primary, onPrimary, primaryContainer, onPrimaryContainer;
  final Color secondary, onSecondary, secondaryContainer, onSecondaryContainer;
  final Color error, onError, errorContainer, onErrorContainer;
  final Color inverse, onInverse, inversePrimary, desk, sheet, shadow;
  final String paperDefault;
}

class NoemtTheme {
  /// Brand accent: deep ink teal.
  static const Color accent = Color(0xFF0E6B63);
  static const Color success = Color(0xFF2E8B57);
  static const Color warning = Color(0xFFB7791F);
  static const double minTap = 48;

  static const _light = _Tones(
    bg: Color(0xFFF6F2EA),
    surface: Color(0xFFFCFAF5),
    lowest: Color(0xFFFFFFFF),
    low: Color(0xFFF9F5EE),
    container: Color(0xFFF0EADF),
    high: Color(0xFFE9E2D5),
    highest: Color(0xFFE2DACB),
    ink: Color(0xFF1C2523),
    inkSoft: Color(0xFF5B645F),
    outline: Color(0xFFA49D8D),
    line: Color(0xFFE2DACB),
    primary: Color(0xFF0E6B63),
    onPrimary: Color(0xFFFFFFFF),
    primaryContainer: Color(0xFFCCE8E1),
    onPrimaryContainer: Color(0xFF053A35),
    secondary: Color(0xFF94570F),
    onSecondary: Color(0xFFFFFFFF),
    secondaryContainer: Color(0xFFF5E2C2),
    onSecondaryContainer: Color(0xFF3A2203),
    error: Color(0xFFB0362A),
    onError: Color(0xFFFFFFFF),
    errorContainer: Color(0xFFF8DDD7),
    onErrorContainer: Color(0xFF4A0F08),
    inverse: Color(0xFF223330),
    onInverse: Color(0xFFF3EEE3),
    inversePrimary: Color(0xFF86D8CA),
    desk: Color(0xFFE6E0D4),
    sheet: Color(0xFFFFFDF8),
    shadow: Color(0xFF3B2F1C),
    paperDefault: '#FFFFFF',
  );

  static const _paperTones = _Tones(
    bg: Color(0xFFEFE6D3),
    surface: Color(0xFFF8F1E2),
    lowest: Color(0xFFFCF8EE),
    low: Color(0xFFF5EDDC),
    container: Color(0xFFEDE2CC),
    high: Color(0xFFE6D9C0),
    highest: Color(0xFFDED0B4),
    ink: Color(0xFF2A2419),
    inkSoft: Color(0xFF6B604C),
    outline: Color(0xFFA8987A),
    line: Color(0xFFDCCDB0),
    primary: Color(0xFF0D625B),
    onPrimary: Color(0xFFFFFFFF),
    primaryContainer: Color(0xFFCFE4D9),
    onPrimaryContainer: Color(0xFF05362F),
    secondary: Color(0xFF8E520C),
    onSecondary: Color(0xFFFFFFFF),
    secondaryContainer: Color(0xFFF1DDB8),
    onSecondaryContainer: Color(0xFF3A2203),
    error: Color(0xFFA93428),
    onError: Color(0xFFFFFFFF),
    errorContainer: Color(0xFFF4D9CF),
    onErrorContainer: Color(0xFF4A0F08),
    inverse: Color(0xFF2E2A20),
    onInverse: Color(0xFFF6EFDF),
    inversePrimary: Color(0xFF86D8CA),
    desk: Color(0xFFE2D6BE),
    sheet: Color(0xFFFCF6E8),
    shadow: Color(0xFF4A3818),
    paperDefault: '#FBF6EA',
  );

  static const _darkTones = _Tones(
    bg: Color(0xFF101514),
    surface: Color(0xFF171D1C),
    lowest: Color(0xFF0B0F0E),
    low: Color(0xFF141A19),
    container: Color(0xFF1C2422),
    high: Color(0xFF242D2B),
    highest: Color(0xFF2C3634),
    ink: Color(0xFFECE7DC),
    inkSoft: Color(0xFFA6AEA8),
    outline: Color(0xFF5E6965),
    line: Color(0xFF2B3533),
    primary: Color(0xFF6BD0C0),
    onPrimary: Color(0xFF00332D),
    primaryContainer: Color(0xFF15504A),
    onPrimaryContainer: Color(0xFFC2EFE6),
    secondary: Color(0xFFE5B36D),
    onSecondary: Color(0xFF3B2600),
    secondaryContainer: Color(0xFF5A3E10),
    onSecondaryContainer: Color(0xFFFBE2BC),
    error: Color(0xFFF2988C),
    onError: Color(0xFF4A0F08),
    errorContainer: Color(0xFF6B231A),
    onErrorContainer: Color(0xFFFCDAD3),
    inverse: Color(0xFFE9E4D8),
    onInverse: Color(0xFF1C2321),
    inversePrimary: Color(0xFF0E6B63),
    desk: Color(0xFF080B0A),
    sheet: Color(0xFFF7F3EA),
    shadow: Color(0xFF000000),
    paperDefault: '#FFFFFF',
  );

  static final ThemeData _lightTheme = _build(Brightness.light, _light);
  static final ThemeData _darkTheme = _build(Brightness.dark, _darkTones);
  static final ThemeData _paperTheme = _build(Brightness.light, _paperTones);
  static ThemeData light() => _lightTheme;
  static ThemeData dark() => _darkTheme;
  static ThemeData paper() => _paperTheme;

  /// Applies the serif display face to [style].
  static TextStyle serif(TextStyle? style) =>
      (style ?? const TextStyle()).copyWith(fontFamily: serifFamily, fontFamilyFallback: serifFallback);

  static ThemeData _build(Brightness brightness, _Tones t) {
    final dark = brightness == Brightness.dark;
    final scheme = ColorScheme(
      brightness: brightness,
      primary: t.primary,
      onPrimary: t.onPrimary,
      primaryContainer: t.primaryContainer,
      onPrimaryContainer: t.onPrimaryContainer,
      secondary: t.secondary,
      onSecondary: t.onSecondary,
      secondaryContainer: t.secondaryContainer,
      onSecondaryContainer: t.onSecondaryContainer,
      tertiary: dark ? const Color(0xFF9DB7E8) : const Color(0xFF34558C),
      onTertiary: dark ? const Color(0xFF0E2350) : Colors.white,
      error: t.error,
      onError: t.onError,
      errorContainer: t.errorContainer,
      onErrorContainer: t.onErrorContainer,
      surface: t.surface,
      onSurface: t.ink,
      onSurfaceVariant: t.inkSoft,
      surfaceContainerLowest: t.lowest,
      surfaceContainerLow: t.low,
      surfaceContainer: t.container,
      surfaceContainerHigh: t.high,
      surfaceContainerHighest: t.highest,
      surfaceTint: Colors.transparent,
      outline: t.outline,
      outlineVariant: t.line,
      shadow: t.shadow,
      scrim: Colors.black,
      inverseSurface: t.inverse,
      onInverseSurface: t.onInverse,
      inversePrimary: t.inversePrimary,
    );
    final base = ThemeData(
      useMaterial3: true,
      brightness: brightness,
      colorScheme: scheme,
      scaffoldBackgroundColor: t.bg,
      canvasColor: t.bg,
      materialTapTargetSize: MaterialTapTargetSize.padded,
    );
    final b = base.textTheme.apply(bodyColor: t.ink, displayColor: t.ink);
    final text = b.copyWith(
      displaySmall: serif(b.displaySmall).copyWith(fontWeight: FontWeight.w600, letterSpacing: -0.6),
      headlineLarge: serif(b.headlineLarge).copyWith(fontWeight: FontWeight.w600, letterSpacing: -0.5),
      headlineMedium: serif(b.headlineMedium).copyWith(fontSize: 28, fontWeight: FontWeight.w600, letterSpacing: -0.4),
      headlineSmall: serif(b.headlineSmall).copyWith(fontWeight: FontWeight.w600, letterSpacing: -0.2),
      titleLarge: serif(b.titleLarge).copyWith(fontSize: 21, fontWeight: FontWeight.w600, letterSpacing: -0.1),
      titleMedium: b.titleMedium?.copyWith(fontWeight: FontWeight.w600, letterSpacing: 0.05),
      titleSmall: b.titleSmall?.copyWith(fontWeight: FontWeight.w600, letterSpacing: 0.05),
      bodyLarge: b.bodyLarge?.copyWith(height: 1.45),
      bodyMedium: b.bodyMedium?.copyWith(height: 1.4),
      labelLarge: b.labelLarge?.copyWith(fontWeight: FontWeight.w600, letterSpacing: 0.2),
      labelSmall: b.labelSmall?.copyWith(fontWeight: FontWeight.w700, letterSpacing: 0.4),
    );
    final overlay = (dark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark).copyWith(
      statusBarColor: Colors.transparent,
      systemNavigationBarColor: Colors.transparent,
      systemNavigationBarContrastEnforced: false,
    );
    final fieldBorder = UnderlineInputBorder(
      borderRadius: const BorderRadius.vertical(top: Radius.circular(Radii.sm)),
      borderSide: BorderSide(color: t.outline.withValues(alpha: 0.7)),
    );
    final roundedMd = RoundedRectangleBorder(borderRadius: BorderRadius.circular(Radii.md));
    return base.copyWith(
      textTheme: text,
      extensions: [
        WritePalette(
          desk: t.desk,
          paperDefault: t.paperDefault,
          sheet: t.sheet,
          rule: t.line,
          ochre: dark ? const Color(0xFFE5B36D) : const Color(0xFFC68A1A),
          shadow: t.shadow,
        ),
      ],
      appBarTheme: AppBarTheme(
        backgroundColor: t.bg,
        surfaceTintColor: Colors.transparent,
        foregroundColor: t.ink,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        titleTextStyle: text.titleLarge?.copyWith(color: t.ink),
        systemOverlayStyle: overlay,
      ),
      cardTheme: CardThemeData(
        color: t.surface,
        elevation: 0,
        margin: EdgeInsets.zero,
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(Radii.lg)),
      ),
      listTileTheme: ListTileThemeData(
        contentPadding: const EdgeInsets.symmetric(horizontal: Space.lg),
        iconColor: t.inkSoft,
        selectedColor: t.primary,
        selectedTileColor: t.primaryContainer.withValues(alpha: 0.55),
        minVerticalPadding: 10,
        shape: roundedMd,
        titleTextStyle: text.bodyLarge?.copyWith(fontWeight: FontWeight.w500, color: t.ink),
        subtitleTextStyle: text.bodyMedium?.copyWith(color: t.inkSoft),
      ),
      dividerTheme: DividerThemeData(color: t.line, thickness: 1, space: 1),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: t.surface,
        surfaceTintColor: Colors.transparent,
        modalBackgroundColor: t.surface,
        modalBarrierColor: Colors.black.withValues(alpha: dark ? 0.55 : 0.32),
        showDragHandle: true,
        dragHandleColor: t.outline.withValues(alpha: 0.6),
        dragHandleSize: const Size(40, 4),
        shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(Radii.xl))),
        clipBehavior: Clip.antiAlias,
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: t.surface,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(Radii.xl)),
        titleTextStyle: text.headlineSmall?.copyWith(color: t.ink, fontSize: 22),
        contentTextStyle: text.bodyMedium?.copyWith(color: t.inkSoft),
      ),
      popupMenuTheme: PopupMenuThemeData(
        color: t.surface,
        surfaceTintColor: Colors.transparent,
        elevation: 6,
        shadowColor: t.shadow.withValues(alpha: 0.4),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(Radii.md), side: BorderSide(color: t.line)),
        textStyle: text.bodyLarge?.copyWith(color: t.ink),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: t.inverse,
        contentTextStyle: text.bodyMedium?.copyWith(color: t.onInverse),
        actionTextColor: t.inversePrimary,
        elevation: 2,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(Radii.md)),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: t.container.withValues(alpha: dark ? 1 : 0.75),
        contentPadding: const EdgeInsets.symmetric(horizontal: Space.lg, vertical: 14),
        border: fieldBorder,
        enabledBorder: fieldBorder,
        disabledBorder: fieldBorder.copyWith(borderSide: BorderSide(color: t.line)),
        focusedBorder: fieldBorder.copyWith(borderSide: BorderSide(color: t.primary, width: 2)),
        errorBorder: fieldBorder.copyWith(borderSide: BorderSide(color: t.error)),
        focusedErrorBorder: fieldBorder.copyWith(borderSide: BorderSide(color: t.error, width: 2)),
        prefixIconColor: t.inkSoft,
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          minimumSize: const Size(64, minTap),
          padding: const EdgeInsets.symmetric(horizontal: Space.xl),
          textStyle: text.labelLarge?.copyWith(fontWeight: FontWeight.w700, fontSize: 15),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(Radii.md)),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(64, minTap),
          padding: const EdgeInsets.symmetric(horizontal: Space.lg),
          foregroundColor: t.ink,
          side: BorderSide(color: t.outline.withValues(alpha: 0.6)),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(Radii.md)),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          minimumSize: const Size(48, minTap),
          textStyle: text.labelLarge,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(Radii.md)),
        ),
      ),
      floatingActionButtonTheme: FloatingActionButtonThemeData(
        backgroundColor: t.primary,
        foregroundColor: t.onPrimary,
        elevation: 3,
        focusElevation: 3,
        hoverElevation: 4,
        highlightElevation: 2,
        extendedTextStyle: text.labelLarge?.copyWith(fontWeight: FontWeight.w700, fontSize: 15, letterSpacing: 0.3),
        shape: const RoundedRectangleBorder(borderRadius: Radii.dogEar),
      ),
      chipTheme: base.chipTheme.copyWith(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(Radii.sm)),
        side: BorderSide(color: t.line),
        backgroundColor: t.low,
        selectedColor: t.primaryContainer,
        checkmarkColor: t.onPrimaryContainer,
        labelStyle: text.labelLarge?.copyWith(color: t.ink),
      ),
      segmentedButtonTheme: SegmentedButtonThemeData(
        style: SegmentedButton.styleFrom(
          selectedBackgroundColor: t.primaryContainer,
          selectedForegroundColor: t.onPrimaryContainer,
          side: BorderSide(color: t.line),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(Radii.md)),
        ),
      ),
      switchTheme: SwitchThemeData(
        trackOutlineColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? Colors.transparent : t.outline),
      ),
      sliderTheme: SliderThemeData(
        trackHeight: 4,
        activeTrackColor: t.primary,
        inactiveTrackColor: t.ink.withValues(alpha: 0.12),
        thumbColor: t.primary,
        overlayColor: t.primary.withValues(alpha: 0.12),
      ),
      progressIndicatorTheme: ProgressIndicatorThemeData(
        color: t.primary,
        linearTrackColor: t.ink.withValues(alpha: 0.08),
        refreshBackgroundColor: t.surface,
      ),
      tooltipTheme: TooltipThemeData(
        waitDuration: const Duration(milliseconds: 400),
        decoration: BoxDecoration(color: t.inverse, borderRadius: BorderRadius.circular(Radii.xs)),
        textStyle: text.bodySmall?.copyWith(color: t.onInverse),
      ),
      drawerTheme: DrawerThemeData(
        backgroundColor: t.surface,
        surfaceTintColor: Colors.transparent,
        shape: const RoundedRectangleBorder(borderRadius: BorderRadius.horizontal(right: Radius.circular(Radii.xl))),
      ),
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
