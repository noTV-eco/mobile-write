// Material 3 Expressive from the shared noemt_m3e package: colours from the account theme (ink navy until
// one is chosen), Roboto Flex, the M3E shape scale. Highlighter yellow only for the active tool and
// highlights; solid cloth colours on the notebook covers.
import 'package:material_ui/material_ui.dart';
import 'package:noemt_m3e/noemt_m3e.dart';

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

/// Corner radii from the M3E shape scale.
abstract final class Radii {
  static const double sm = M3eShape.small;
  static const double md = M3eShape.medium;
  static const double lg = M3eShape.large;
  static const double pill = M3eShape.full;
}

abstract final class Motion {
  static const Duration fast = Duration(milliseconds: 150);
  static const Duration medium = Duration(milliseconds: 250);
  static const Curve curve = M3eMotion.emphasized;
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

class NoemtTheme {
  static const Color success = Color(0xFF2E7D4F);
  static const double minTap = 48;

  /// Bookmark ribbon on favourite covers.
  static const Color ribbon = Color(0xFFC0392B);

  /// App accent (ink navy): the seed until the account has a theme.
  static const Color accentSeed = Color(0xFF1F3B70);

  /// Highlighter yellow: functional (the active tool and highlights), so it stays fixed.
  static const Color _highlight = Color(0xFFF5DC5A);
  static const Color _highlightDark = Color(0xFFE3CF68);

  static AccountTheme get _fallback => AccountTheme.fallback.copyWith(seed: accentSeed);
  static final Map<String, ThemeData> _cache = {};

  /// Material 3 Expressive themes for the account theme (fallback: the ink-navy accent).
  static ThemeData light([AccountTheme? t]) => _build(t ?? _fallback, Brightness.light);
  static ThemeData dark([AccountTheme? t]) => _build(t ?? _fallback, Brightness.dark);

  /// Low-glare light variant: toned ground and pages.
  static ThemeData paper([AccountTheme? t]) => _build(t ?? _fallback, Brightness.light, paper: true);

  static ThemeData _build(AccountTheme t, Brightness b, {bool paper = false}) {
    final base = NoemtM3e.theme(t, b);
    final key = '${identityHashCode(base)}|$paper';
    final hit = _cache[key];
    if (hit != null) return hit;
    if (_cache.length > 16) _cache.clear();
    final dark = b == Brightness.dark;
    var theme = base;
    if (paper) {
      final cs = base.colorScheme;
      theme = NoemtM3e.fromScheme(
        cs.copyWith(
          surface: cs.surfaceContainer,
          surfaceContainerLowest: cs.surfaceContainerLow,
          surfaceContainerLow: cs.surfaceContainerHigh,
        ),
        density: base.visualDensity,
      );
    }
    final cs = theme.colorScheme;
    return _cache[key] = theme.copyWith(
      extensions: [
        WritePalette(
          desk: paper ? cs.surfaceContainerHighest : (dark ? cs.surfaceContainerLowest : cs.surfaceContainerHigh),
          paperDefault: paper ? '#F6F6F4' : '#FFFFFF',
          highlight: dark ? _highlightDark : _highlight,
          onHighlight: const Color(0xFF1A1C20),
        ),
      ],
    );
  }
}

extension ThemeX on BuildContext {
  WritePalette get palette => Theme.of(this).extension<WritePalette>() ?? NoemtTheme.light().extension<WritePalette>()!;
  Color get desk => palette.desk;
}
