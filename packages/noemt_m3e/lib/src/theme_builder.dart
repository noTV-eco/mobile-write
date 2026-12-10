// Builds the Material 3 Expressive ThemeData every noTV app uses: colours from the account theme
// (seed x scheme x contrast, light/dark), Roboto Flex, the M3E shape scale on every component,
// press shape-morph on buttons, tonal containers and the 2024+ progress/slider styles.
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'account_theme.dart';
import 'tokens.dart';

/// Font family bundled with this package (static Roboto Flex instances 400..800, Latin subset).
const String kM3eFontFamily = 'RobotoFlex';
const String kM3ePackage = 'noemt_m3e';

abstract final class NoemtM3e {
  static final Map<String, ThemeData> _cache = {};

  /// The ColorScheme for [theme] (optionally with another seed, e.g. album art) and [brightness].
  static ColorScheme scheme(AccountTheme theme, Brightness brightness, {Color? seed}) =>
      ColorScheme.fromSeed(
        seedColor: seed ?? theme.seed,
        brightness: brightness,
        dynamicSchemeVariant: theme.variant,
        contrastLevel: theme.contrastLevel,
      );

  /// Full ThemeData. Cached per (scheme, seed, contrast, scale, brightness) because building is not free.
  static ThemeData theme(
    AccountTheme theme,
    Brightness brightness, {
    Color? seed,
    bool bundledFont = true,
  }) {
    final key = '${theme.scheme}|${(seed ?? theme.seed).toARGB32()}|${theme.contrast}|${theme.scale}|$brightness|$bundledFont';
    final hit = _cache[key];
    if (hit != null) return hit;
    if (_cache.length > 24) _cache.clear();
    return _cache[key] = fromScheme(
      scheme(theme, brightness, seed: seed),
      density: theme.density,
      bundledFont: bundledFont,
    );
  }

  /// ThemeData around any ColorScheme (also used for album-art grounds in the music app).
  static ThemeData fromScheme(
    ColorScheme cs, {
    VisualDensity density = VisualDensity.standard,
    bool bundledFont = true,
  }) {
    final dark = cs.brightness == Brightness.dark;
    final base = Typography.material2021(platform: defaultTargetPlatform, colorScheme: cs);
    final family = bundledFont ? kM3eFontFamily : null;
    final package = bundledFont ? kM3ePackage : null;
    final text = _expressiveText(dark ? base.white : base.black, cs).apply(
      fontFamily: family,
      package: package,
      bodyColor: cs.onSurface,
      displayColor: cs.onSurface,
    );

    // Press shape morph: round -> squarer while pressed (Material animates the shape change).
    WidgetStateProperty<OutlinedBorder> morph({double pressed = M3eShape.medium}) =>
        WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.pressed)
              ? RoundedRectangleBorder(borderRadius: M3eShape.all(pressed))
              : const StadiumBorder(),
        );
    const btnPad = WidgetStatePropertyAll(EdgeInsets.symmetric(horizontal: 24, vertical: 10));
    const btnMin = WidgetStatePropertyAll(Size(48, 48));
    final btnText = WidgetStatePropertyAll(text.labelLarge?.copyWith(fontWeight: FontWeight.w600));
    const motionDur = Duration(milliseconds: 220);

    final fieldRadius = M3eShape.all(M3eShape.large);

    return ThemeData(
      useMaterial3: true,
      colorScheme: cs,
      brightness: cs.brightness,
      visualDensity: density,
      materialTapTargetSize: MaterialTapTargetSize.padded,
      fontFamily: family,
      package: package,
      textTheme: text,
      scaffoldBackgroundColor: cs.surface,
      canvasColor: cs.surface,
      splashFactory: defaultTargetPlatform == TargetPlatform.android ? InkSparkle.splashFactory : InkRipple.splashFactory,
      pageTransitionsTheme: PageTransitionsTheme(
        builders: {
          // iOS / macOS keep the platform's Cupertino slide.
          ...const PageTransitionsTheme().builders,
          // Predictive back: peek at the previous screen while swiping back (Android 14+).
          TargetPlatform.android: const PredictiveBackPageTransitionsBuilder(),
        },
      ),
      appBarTheme: AppBarTheme(
        backgroundColor: cs.surface,
        foregroundColor: cs.onSurface,
        surfaceTintColor: Colors.transparent,
        scrolledUnderElevation: 0,
        elevation: 0,
        centerTitle: false,
        titleSpacing: M3eSpace.page,
        titleTextStyle: text.titleLarge?.copyWith(fontWeight: FontWeight.w600, color: cs.onSurface),
        iconTheme: IconThemeData(color: cs.onSurfaceVariant),
        actionsIconTheme: IconThemeData(color: cs.onSurfaceVariant),
        // Edge-to-edge: transparent system bars, icons readable on the surface.
        systemOverlayStyle: (dark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark).copyWith(
          statusBarColor: Colors.transparent,
          systemNavigationBarColor: Colors.transparent,
          systemNavigationBarContrastEnforced: false,
        ),
      ),
      cardTheme: CardThemeData(
        color: cs.surfaceContainerLow,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        margin: EdgeInsets.zero,
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(borderRadius: M3eShape.all(M3eShape.largeIncreased)),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: ButtonStyle(shape: morph(), padding: btnPad, minimumSize: btnMin, textStyle: btnText, animationDuration: motionDur),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ButtonStyle(
          shape: morph(),
          padding: btnPad,
          minimumSize: btnMin,
          textStyle: btnText,
          animationDuration: motionDur,
          elevation: const WidgetStatePropertyAll(0),
          backgroundColor: WidgetStateProperty.resolveWith(
            (s) => s.contains(WidgetState.disabled) ? cs.onSurface.withValues(alpha: 0.12) : cs.surfaceContainerHigh,
          ),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: ButtonStyle(
          shape: morph(),
          padding: btnPad,
          minimumSize: btnMin,
          textStyle: btnText,
          animationDuration: motionDur,
          side: WidgetStateProperty.resolveWith(
            (s) => BorderSide(color: s.contains(WidgetState.disabled) ? cs.onSurface.withValues(alpha: 0.12) : cs.outlineVariant),
          ),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: ButtonStyle(
          shape: morph(),
          minimumSize: btnMin,
          textStyle: btnText,
          animationDuration: motionDur,
          padding: const WidgetStatePropertyAll(EdgeInsets.symmetric(horizontal: 16, vertical: 10)),
        ),
      ),
      iconButtonTheme: IconButtonThemeData(
        style: ButtonStyle(
          minimumSize: btnMin,
          animationDuration: motionDur,
          shape: WidgetStateProperty.resolveWith(
            (s) => s.contains(WidgetState.pressed) || s.contains(WidgetState.selected)
                ? RoundedRectangleBorder(borderRadius: M3eShape.all(M3eShape.medium))
                : const CircleBorder(),
          ),
        ),
      ),
      segmentedButtonTheme: SegmentedButtonThemeData(
        style: ButtonStyle(
          minimumSize: btnMin,
          textStyle: btnText,
          side: WidgetStatePropertyAll(BorderSide(color: cs.outlineVariant)),
          shape: const WidgetStatePropertyAll(StadiumBorder()),
        ),
      ),
      floatingActionButtonTheme: FloatingActionButtonThemeData(
        backgroundColor: cs.primaryContainer,
        foregroundColor: cs.onPrimaryContainer,
        elevation: 2,
        focusElevation: 2,
        hoverElevation: 3,
        highlightElevation: 2,
        shape: RoundedRectangleBorder(borderRadius: M3eShape.all(M3eShape.large)),
        largeSizeConstraints: const BoxConstraints.tightFor(width: 96, height: 96),
        extendedTextStyle: text.titleMedium?.copyWith(fontWeight: FontWeight.w600),
      ),
      chipTheme: ChipThemeData(
        shape: RoundedRectangleBorder(borderRadius: M3eShape.all(M3eShape.small)),
        side: BorderSide(color: cs.outlineVariant),
        labelStyle: text.labelLarge,
        backgroundColor: cs.surface,
        selectedColor: cs.secondaryContainer,
        secondarySelectedColor: cs.secondaryContainer,
        checkmarkColor: cs.onSecondaryContainer,
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
      ),
      navigationBarTheme: NavigationBarThemeData(
        height: 72,
        elevation: 0,
        backgroundColor: cs.surfaceContainer,
        surfaceTintColor: Colors.transparent,
        indicatorColor: cs.secondaryContainer,
        indicatorShape: const StadiumBorder(),
        labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
        iconTheme: WidgetStateProperty.resolveWith(
          (s) => IconThemeData(
            size: 24,
            color: s.contains(WidgetState.selected) ? cs.onSecondaryContainer : cs.onSurfaceVariant,
          ),
        ),
        labelTextStyle: WidgetStateProperty.resolveWith(
          (s) => text.labelMedium?.copyWith(
            fontWeight: s.contains(WidgetState.selected) ? FontWeight.w700 : FontWeight.w500,
            color: s.contains(WidgetState.selected) ? cs.onSurface : cs.onSurfaceVariant,
          ),
        ),
      ),
      navigationRailTheme: NavigationRailThemeData(
        backgroundColor: cs.surface,
        indicatorColor: cs.secondaryContainer,
        indicatorShape: const StadiumBorder(),
        selectedIconTheme: IconThemeData(color: cs.onSecondaryContainer),
        unselectedIconTheme: IconThemeData(color: cs.onSurfaceVariant),
        selectedLabelTextStyle: text.labelMedium?.copyWith(fontWeight: FontWeight.w700, color: cs.onSurface),
        unselectedLabelTextStyle: text.labelMedium?.copyWith(color: cs.onSurfaceVariant),
        labelType: NavigationRailLabelType.all,
        groupAlignment: -0.6,
      ),
      navigationDrawerTheme: NavigationDrawerThemeData(
        backgroundColor: cs.surfaceContainerLow,
        indicatorColor: cs.secondaryContainer,
        indicatorShape: const StadiumBorder(),
      ),
      tabBarTheme: TabBarThemeData(
        dividerColor: Colors.transparent,
        labelColor: cs.primary,
        unselectedLabelColor: cs.onSurfaceVariant,
        labelStyle: text.titleSmall?.copyWith(fontWeight: FontWeight.w700),
        unselectedLabelStyle: text.titleSmall,
        indicatorSize: TabBarIndicatorSize.label,
        indicator: UnderlineTabIndicator(
          borderSide: BorderSide(color: cs.primary, width: 3),
          borderRadius: const BorderRadius.vertical(top: Radius.circular(3)),
        ),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: cs.surfaceContainerLow,
        modalBackgroundColor: cs.surfaceContainerLow,
        surfaceTintColor: Colors.transparent,
        showDragHandle: true,
        dragHandleColor: cs.onSurfaceVariant.withValues(alpha: 0.4),
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(M3eShape.extraLarge)),
        ),
        clipBehavior: Clip.antiAlias,
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: cs.surfaceContainerHigh,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(borderRadius: M3eShape.all(M3eShape.extraLarge)),
        titleTextStyle: text.headlineSmall?.copyWith(color: cs.onSurface),
        contentTextStyle: text.bodyMedium?.copyWith(color: cs.onSurfaceVariant),
      ),
      popupMenuTheme: PopupMenuThemeData(
        color: cs.surfaceContainer,
        surfaceTintColor: Colors.transparent,
        elevation: 3,
        shape: RoundedRectangleBorder(borderRadius: M3eShape.all(M3eShape.large)),
        textStyle: text.bodyLarge,
      ),
      menuTheme: MenuThemeData(
        style: MenuStyle(
          backgroundColor: WidgetStatePropertyAll(cs.surfaceContainer),
          surfaceTintColor: const WidgetStatePropertyAll(Colors.transparent),
          shape: WidgetStatePropertyAll(RoundedRectangleBorder(borderRadius: M3eShape.all(M3eShape.large))),
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: cs.inverseSurface,
        contentTextStyle: text.bodyMedium?.copyWith(color: cs.onInverseSurface),
        actionTextColor: cs.inversePrimary,
        shape: RoundedRectangleBorder(borderRadius: M3eShape.all(M3eShape.medium)),
        elevation: 2,
        insetPadding: const EdgeInsets.fromLTRB(M3eSpace.page, 0, M3eSpace.page, M3eSpace.md),
      ),
      tooltipTheme: TooltipThemeData(
        decoration: BoxDecoration(color: cs.inverseSurface, borderRadius: M3eShape.all(M3eShape.small)),
        textStyle: text.bodySmall?.copyWith(color: cs.onInverseSurface),
        waitDuration: const Duration(milliseconds: 500),
      ),
      inputDecorationTheme: InputDecorationThemeData(
        filled: true,
        fillColor: cs.surfaceContainerHighest,
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
        border: OutlineInputBorder(borderRadius: fieldRadius, borderSide: BorderSide.none),
        enabledBorder: OutlineInputBorder(borderRadius: fieldRadius, borderSide: BorderSide.none),
        focusedBorder: OutlineInputBorder(borderRadius: fieldRadius, borderSide: BorderSide(color: cs.primary, width: 2)),
        errorBorder: OutlineInputBorder(borderRadius: fieldRadius, borderSide: BorderSide(color: cs.error, width: 1)),
        focusedErrorBorder: OutlineInputBorder(borderRadius: fieldRadius, borderSide: BorderSide(color: cs.error, width: 2)),
        hintStyle: text.bodyLarge?.copyWith(color: cs.onSurfaceVariant),
        labelStyle: text.bodyLarge?.copyWith(color: cs.onSurfaceVariant),
        prefixIconColor: cs.onSurfaceVariant,
        suffixIconColor: cs.onSurfaceVariant,
      ),
      searchBarTheme: SearchBarThemeData(
        elevation: const WidgetStatePropertyAll(0),
        backgroundColor: WidgetStatePropertyAll(cs.surfaceContainerHigh),
        surfaceTintColor: const WidgetStatePropertyAll(Colors.transparent),
        shape: const WidgetStatePropertyAll(StadiumBorder()),
        constraints: const BoxConstraints(minHeight: 56),
        padding: const WidgetStatePropertyAll(EdgeInsets.symmetric(horizontal: 16)),
        textStyle: WidgetStatePropertyAll(text.bodyLarge),
        hintStyle: WidgetStatePropertyAll(text.bodyLarge?.copyWith(color: cs.onSurfaceVariant)),
      ),
      listTileTheme: ListTileThemeData(
        contentPadding: const EdgeInsets.symmetric(horizontal: M3eSpace.page),
        minVerticalPadding: 10,
        iconColor: cs.onSurfaceVariant,
        titleTextStyle: text.bodyLarge?.copyWith(color: cs.onSurface),
        subtitleTextStyle: text.bodyMedium?.copyWith(color: cs.onSurfaceVariant),
        selectedColor: cs.onSecondaryContainer,
        selectedTileColor: cs.secondaryContainer,
        shape: RoundedRectangleBorder(borderRadius: M3eShape.all(M3eShape.large)),
      ),
      expansionTileTheme: ExpansionTileThemeData(
        shape: RoundedRectangleBorder(borderRadius: M3eShape.all(M3eShape.large)),
        collapsedShape: RoundedRectangleBorder(borderRadius: M3eShape.all(M3eShape.large)),
      ),
      dividerTheme: DividerThemeData(color: cs.outlineVariant, thickness: 1, space: 1),
      progressIndicatorTheme: ProgressIndicatorThemeData(
        // ignore: deprecated_member_use
        year2023: false,
        color: cs.primary,
        linearTrackColor: cs.secondaryContainer,
        circularTrackColor: cs.secondaryContainer,
      ),
      sliderTheme: SliderThemeData(
        // ignore: deprecated_member_use
        year2023: false,
        activeTrackColor: cs.primary,
        inactiveTrackColor: cs.secondaryContainer,
        thumbColor: cs.primary,
        trackHeight: 16,
      ),
      switchTheme: SwitchThemeData(
        thumbIcon: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.selected) ? const Icon(Icons.check_rounded, size: 16) : null,
        ),
      ),
      badgeTheme: BadgeThemeData(backgroundColor: cs.error, textColor: cs.onError),
      drawerTheme: DrawerThemeData(
        backgroundColor: cs.surfaceContainerLow,
        surfaceTintColor: Colors.transparent,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.horizontal(right: Radius.circular(M3eShape.largeIncreased)),
        ),
      ),
      bottomAppBarTheme: BottomAppBarThemeData(color: cs.surfaceContainer, surfaceTintColor: Colors.transparent, elevation: 0),
      scrollbarTheme: ScrollbarThemeData(
        radius: const Radius.circular(M3eShape.full),
        thumbColor: WidgetStatePropertyAll(cs.onSurfaceVariant.withValues(alpha: 0.4)),
      ),
    );
  }

  /// M3E type: baseline scale with emphasized weights on display/headline (bold oversized headings).
  static TextTheme _expressiveText(TextTheme t, ColorScheme cs) => t.copyWith(
    displayLarge: t.displayLarge?.copyWith(fontWeight: FontWeight.w500, letterSpacing: -0.5),
    displayMedium: t.displayMedium?.copyWith(fontWeight: FontWeight.w500, letterSpacing: -0.25),
    displaySmall: t.displaySmall?.copyWith(fontWeight: FontWeight.w500),
    headlineLarge: t.headlineLarge?.copyWith(fontWeight: FontWeight.w600),
    headlineMedium: t.headlineMedium?.copyWith(fontWeight: FontWeight.w600),
    headlineSmall: t.headlineSmall?.copyWith(fontWeight: FontWeight.w600),
    titleLarge: t.titleLarge?.copyWith(fontWeight: FontWeight.w500),
    titleMedium: t.titleMedium?.copyWith(fontWeight: FontWeight.w600),
    titleSmall: t.titleSmall?.copyWith(fontWeight: FontWeight.w600),
    labelLarge: t.labelLarge?.copyWith(fontWeight: FontWeight.w600),
  );
}

/// Emphasized variant of a type style (M3E "emphasized": one or two weight steps heavier).
TextStyle? emphasized(TextStyle? s, {int steps = 2}) {
  if (s == null) return null;
  final w = (s.fontWeight ?? FontWeight.w400).value + 100 * steps;
  return s.copyWith(fontWeight: FontWeight.values[((w.clamp(100, 900)) ~/ 100) - 1]);
}
