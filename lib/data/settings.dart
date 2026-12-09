// User preferences (device-local), persisted with shared_preferences.
import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

enum AppThemeMode { system, light, dark, paper }

enum PalmSensitivity { low, medium, high }

/// What a pen button / Apple Pencil gesture does.
enum PenAction { none, toggleEraser, previousTool, lasso, undo, highlighter, colorPalette }

class ToolPreset {
  const ToolPreset(this.tool, this.color, this.width);
  final String tool, color;
  final double width;
  Map<String, dynamic> toJson() => {'tool': tool, 'color': color, 'width': width};
  static ToolPreset? fromJson(Object? j) {
    if (j is! Map || j['tool'] is! String || j['color'] is! String || j['width'] is! num) return null;
    return ToolPreset(j['tool'] as String, j['color'] as String, (j['width'] as num).toDouble());
  }

  @override
  bool operator ==(Object other) => other is ToolPreset && other.tool == tool && other.color == color && other.width == width;
  @override
  int get hashCode => Object.hash(tool, color, width);
}

class Settings extends ChangeNotifier {
  Settings._(this._prefs);
  final SharedPreferences? _prefs;

  static Future<Settings> load() async {
    final s = Settings._(await SharedPreferences.getInstance());
    s._read();
    return s;
  }

  /// In-memory settings for tests and previews.
  factory Settings.memory() => Settings._(null);

  bool fingerDrawing = false;

  /// Once a stylus is seen, fingers stop drawing (pan/zoom only).
  bool autoPenOnly = true;
  PalmSensitivity palm = PalmSensitivity.medium;
  bool autoSync = true;
  bool syncOnCellular = true;
  AppThemeMode theme = AppThemeMode.system;
  String defaultTemplate = 'lined';
  String defaultSize = 'a4';
  String defaultTool = 'pen';
  PenAction penButton = PenAction.toggleEraser;
  PenAction pencilDoubleTap = PenAction.toggleEraser;
  PenAction pencilSqueeze = PenAction.colorPalette;
  bool shapeSnap = true;
  bool haptics = true;
  bool recognition = true;
  List<String> recognitionLanguages = ['de', 'en'];
  bool onboardingDone = false;
  bool libraryGrid = true;
  String librarySort = 'manual'; // manual | updated | title | created
  bool palettefloating = false;
  Offset? paletteOffset;
  List<ToolPreset> favourites = const [
    ToolPreset('pen', '#202124', 2.5),
    ToolPreset('pen', '#3157C8', 2.5),
    ToolPreset('pen', '#D43C52', 2.5),
    ToolPreset('highlighter', '#F2E94E', 14),
  ];
  Map<String, String> toolColors = {};
  Map<String, double> toolWidths = {};

  void _read() {
    final p = _prefs;
    if (p == null) return;
    fingerDrawing = p.getBool('fingerDrawing') ?? fingerDrawing;
    autoPenOnly = p.getBool('autoPenOnly') ?? autoPenOnly;
    palm = PalmSensitivity.values.asNameMap()[p.getString('palm')] ?? palm;
    autoSync = p.getBool('autoSync') ?? autoSync;
    syncOnCellular = p.getBool('syncOnCellular') ?? syncOnCellular;
    theme = AppThemeMode.values.asNameMap()[p.getString('theme')] ?? theme;
    defaultTemplate = p.getString('defaultTemplate') ?? defaultTemplate;
    defaultSize = p.getString('defaultSize') ?? defaultSize;
    defaultTool = p.getString('defaultTool') ?? defaultTool;
    penButton = PenAction.values.asNameMap()[p.getString('penButton')] ?? penButton;
    pencilDoubleTap = PenAction.values.asNameMap()[p.getString('pencilDoubleTap')] ?? pencilDoubleTap;
    pencilSqueeze = PenAction.values.asNameMap()[p.getString('pencilSqueeze')] ?? pencilSqueeze;
    shapeSnap = p.getBool('shapeSnap') ?? shapeSnap;
    haptics = p.getBool('haptics') ?? haptics;
    recognition = p.getBool('recognition') ?? recognition;
    recognitionLanguages = p.getStringList('recognitionLanguages') ?? recognitionLanguages;
    onboardingDone = p.getBool('onboardingDone') ?? onboardingDone;
    libraryGrid = p.getBool('libraryGrid') ?? libraryGrid;
    librarySort = p.getString('librarySort') ?? librarySort;
    palettefloating = p.getBool('paletteFloating') ?? palettefloating;
    final po = p.getStringList('paletteOffset');
    if (po != null && po.length == 2) {
      paletteOffset = Offset(double.tryParse(po[0]) ?? 0, double.tryParse(po[1]) ?? 0);
    }
    final fav = p.getString('favourites');
    if (fav != null) {
      try {
        favourites = [for (final j in jsonDecode(fav) as List) ?ToolPreset.fromJson(j)];
      } catch (_) {}
    }
    try {
      toolColors = (jsonDecode(p.getString('toolColors') ?? '{}') as Map).cast<String, String>();
      toolWidths = {
        for (final e in (jsonDecode(p.getString('toolWidths') ?? '{}') as Map).entries) e.key as String: (e.value as num).toDouble(),
      };
    } catch (_) {}
  }

  Future<void> _write() async {
    final p = _prefs;
    if (p == null) return;
    await Future.wait([
      p.setBool('fingerDrawing', fingerDrawing),
      p.setBool('autoPenOnly', autoPenOnly),
      p.setString('palm', palm.name),
      p.setBool('autoSync', autoSync),
      p.setBool('syncOnCellular', syncOnCellular),
      p.setString('theme', theme.name),
      p.setString('defaultTemplate', defaultTemplate),
      p.setString('defaultSize', defaultSize),
      p.setString('defaultTool', defaultTool),
      p.setString('penButton', penButton.name),
      p.setString('pencilDoubleTap', pencilDoubleTap.name),
      p.setString('pencilSqueeze', pencilSqueeze.name),
      p.setBool('shapeSnap', shapeSnap),
      p.setBool('haptics', haptics),
      p.setBool('recognition', recognition),
      p.setStringList('recognitionLanguages', recognitionLanguages),
      p.setBool('onboardingDone', onboardingDone),
      p.setBool('libraryGrid', libraryGrid),
      p.setString('librarySort', librarySort),
      p.setBool('paletteFloating', palettefloating),
      if (paletteOffset != null) p.setStringList('paletteOffset', ['${paletteOffset!.dx}', '${paletteOffset!.dy}']),
      p.setString('favourites', jsonEncode([for (final f in favourites) f.toJson()])),
      p.setString('toolColors', jsonEncode(toolColors)),
      p.setString('toolWidths', jsonEncode(toolWidths)),
    ]);
  }

  /// Applies [change] and persists.
  void update(void Function(Settings s) change) {
    change(this);
    notifyListeners();
    _write();
  }

  /// Contact radius (logical px) above which a touch counts as a palm.
  double get palmRadius => switch (palm) {
    PalmSensitivity.low => 40,
    PalmSensitivity.medium => 26,
    PalmSensitivity.high => 16,
  };
}
