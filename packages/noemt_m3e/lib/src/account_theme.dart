// The per-account M3E theme, the same object the account service stores (plugins/sso/src/account-theme.js)
// and the web design system applies (plugins/design/m3e/src/theme.js):
//
//   { scheme, seed, mode, contrast, scale, updatedAt }
//
// Every app on every device of an account renders with this one theme.
import 'package:material_ui/material_ui.dart';

/// Colour styles, in the order the web picker shows them (same names as the account service).
const List<String> kM3eSchemes = [
  'tonal-spot', 'vibrant', 'expressive', 'content', 'fidelity',
  'neutral', 'monochrome', 'rainbow', 'fruit-salad',
];
const List<String> kM3eModes = ['light', 'dark', 'auto'];
const List<String> kM3eContrasts = ['standard', 'medium', 'high'];
const List<String> kM3eScales = ['compact', 'default', 'comfortable', 'large', 'xlarge'];

/// Preset seed colours (name -> colour), mirrored from plugins/design/m3e/src/palette.mjs. First = platform default.
const Map<String, Color> kM3ePresets = {
  'blue': Color(0xFF1A73E8),
  'violet': Color(0xFF6750A4),
  'teal': Color(0xFF00897B),
  'green': Color(0xFF3B7D23),
  'amber': Color(0xFFF2A900),
  'orange': Color(0xFFE8710A),
  'red': Color(0xFFD93025),
  'pink': Color(0xFFC2185B),
};

/// Web root font factors (palette.mjs SCALE_VALUES). Phones treat `default` as 1.0, so the factor is relative.
const Map<String, double> _kWebScale = {
  'compact': 0.8, 'default': 0.9, 'comfortable': 1.0, 'large': 1.15, 'xlarge': 1.3,
};

const Map<String, double> _kContrastLevel = {'standard': 0.0, 'medium': 0.5, 'high': 1.0};

const Map<String, DynamicSchemeVariant> _kVariants = {
  'tonal-spot': DynamicSchemeVariant.tonalSpot,
  'vibrant': DynamicSchemeVariant.vibrant,
  'expressive': DynamicSchemeVariant.expressive,
  'content': DynamicSchemeVariant.content,
  'fidelity': DynamicSchemeVariant.fidelity,
  'neutral': DynamicSchemeVariant.neutral,
  'monochrome': DynamicSchemeVariant.monochrome,
  'rainbow': DynamicSchemeVariant.rainbow,
  'fruit-salad': DynamicSchemeVariant.fruitSalad,
};

final RegExp _hexRe = RegExp(r'^#?([0-9a-fA-F]{6})$');

/// Parses `#rrggbb` (or `rrggbb`); null when malformed.
Color? parseHexColor(Object? raw) {
  if (raw is! String) return null;
  final m = _hexRe.firstMatch(raw.trim());
  if (m == null) return null;
  return Color(0xFF000000 | int.parse(m.group(1)!, radix: 16));
}

/// `#rrggbb` (lower case) for a colour, alpha ignored.
String hexOfColor(Color c) =>
    '#${(c.toARGB32() & 0xFFFFFF).toRadixString(16).padLeft(6, '0')}';

@immutable
class AccountTheme {
  const AccountTheme({
    this.scheme = 'tonal-spot',
    this.seed = const Color(0xFF1A73E8),
    this.mode = 'auto',
    this.contrast = 'standard',
    this.scale = 'default',
    this.updatedAt = 0,
  });

  /// The platform default (what an account without a stored theme sees on the web).
  static const AccountTheme fallback = AccountTheme();

  final String scheme;
  final Color seed;
  final String mode;
  final String contrast;
  final String scale;
  final int updatedAt;

  /// Strict like the server: unknown values fall back field by field, so a newer server never breaks an old app.
  static AccountTheme? fromJson(Object? json) {
    if (json is! Map) return null;
    String pick(String key, List<String> allowed, String def) {
      final v = json[key];
      return v is String && allowed.contains(v) ? v : def;
    }

    final at = json['updatedAt'];
    return AccountTheme(
      scheme: pick('scheme', kM3eSchemes, 'tonal-spot'),
      seed: parseHexColor(json['seed']) ?? fallback.seed,
      mode: pick('mode', kM3eModes, 'auto'),
      contrast: pick('contrast', kM3eContrasts, 'standard'),
      scale: pick('scale', kM3eScales, 'default'),
      updatedAt: at is num && at.isFinite && at > 0 ? at.toInt() : 0,
    );
  }

  Map<String, Object> toJson() => {
    'scheme': scheme,
    'seed': hexOfColor(seed),
    'mode': mode,
    'contrast': contrast,
    'scale': scale,
    'updatedAt': updatedAt,
  };

  AccountTheme copyWith({
    String? scheme,
    Color? seed,
    String? mode,
    String? contrast,
    String? scale,
    int? updatedAt,
  }) => AccountTheme(
    scheme: scheme ?? this.scheme,
    seed: seed ?? this.seed,
    mode: mode ?? this.mode,
    contrast: contrast ?? this.contrast,
    scale: scale ?? this.scale,
    updatedAt: updatedAt ?? this.updatedAt,
  );

  ThemeMode get themeMode => switch (mode) {
    'light' => ThemeMode.light,
    'dark' => ThemeMode.dark,
    _ => ThemeMode.system,
  };

  DynamicSchemeVariant get variant => _kVariants[scheme] ?? DynamicSchemeVariant.tonalSpot;

  double get contrastLevel => _kContrastLevel[contrast] ?? 0;

  /// Text/UI size multiplier relative to the phone default.
  double get scaleFactor => (_kWebScale[scale] ?? 0.9) / 0.9;

  /// Compact size also tightens touch-free spacing (never below 48 dp targets: Flutter keeps those).
  VisualDensity get density => switch (scale) {
    'compact' => const VisualDensity(horizontal: -1, vertical: -1),
    'large' || 'xlarge' => const VisualDensity(horizontal: 0.5, vertical: 0.5),
    _ => VisualDensity.standard,
  };

  @override
  bool operator ==(Object other) =>
      other is AccountTheme &&
      other.scheme == scheme &&
      other.seed.toARGB32() == seed.toARGB32() &&
      other.mode == mode &&
      other.contrast == contrast &&
      other.scale == scale &&
      other.updatedAt == updatedAt;

  @override
  int get hashCode => Object.hash(scheme, seed.toARGB32(), mode, contrast, scale, updatedAt);

  @override
  String toString() => 'AccountTheme(${toJson()})';
}
