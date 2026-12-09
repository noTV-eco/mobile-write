import 'package:material_ui/material_ui.dart';

import '../data/settings.dart';

enum EditorTool { pen, pencil, marker, highlighter, brush, eraser, lasso, text, tape, laser, hand }

enum EraserMode { stroke, pixel }

enum LassoMode { freeform, rect }

extension EditorToolX on EditorTool {
  bool get isInk => index <= EditorTool.brush.index;

  IconData get icon => switch (this) {
    EditorTool.pen => Icons.edit_rounded,
    EditorTool.pencil => Icons.create_outlined,
    EditorTool.marker => Icons.brush_outlined,
    EditorTool.highlighter => Icons.border_color_rounded,
    EditorTool.brush => Icons.gesture_rounded,
    EditorTool.eraser => Icons.auto_fix_normal_rounded,
    EditorTool.lasso => Icons.highlight_alt_rounded,
    EditorTool.text => Icons.text_fields_rounded,
    EditorTool.tape => Icons.horizontal_rule_rounded,
    EditorTool.laser => Icons.flare_rounded,
    EditorTool.hand => Icons.pan_tool_alt_outlined,
  };

  /// l10n key.
  String get labelKey => 'tool_$name';
}

const inkPalette = [
  '#202124', '#5B6170', '#FFFFFF', '#3157C8', '#1E8FA8', '#17966A', '#7CB342',
  '#F2B400', '#E08A00', '#D43C52', '#C2408F', '#7A4FD0', '#8D6E63',
];
const highlighterPalette = ['#F2E94E', '#FFB74D', '#F48FB1', '#81D4FA', '#A5D6A7', '#CE93D8'];

const _defaultColors = {
  'pen': '#202124',
  'pencil': '#5B6170',
  'marker': '#3157C8',
  'highlighter': '#F2E94E',
  'brush': '#202124',
};
const _defaultWidths = {'pen': 2.5, 'pencil': 2.0, 'marker': 4.0, 'highlighter': 14.0, 'brush': 5.0};
const widthChoices = {
  'pen': [1.0, 1.75, 2.5, 4.0, 6.0],
  'pencil': [1.0, 1.5, 2.0, 3.0, 5.0],
  'marker': [2.0, 3.0, 4.0, 6.0, 9.0],
  'highlighter': [8.0, 11.0, 14.0, 20.0, 28.0],
  'brush': [3.0, 4.0, 5.0, 8.0, 12.0],
};

class ToolState extends ChangeNotifier {
  ToolState(this.settings) {
    tool = EditorTool.values.asNameMap()[settings.defaultTool] ?? EditorTool.pen;
    if (!tool.isInk) tool = EditorTool.pen;
    _lastInk = tool;
  }

  final Settings settings;
  late EditorTool tool;
  EditorTool previous = EditorTool.pen;
  late EditorTool _lastInk;
  EraserMode eraserMode = EraserMode.stroke;
  double eraserSize = 12;
  LassoMode lassoMode = LassoMode.freeform;
  bool ruler = false;

  EditorTool get lastInk => _lastInk;
  String inkTool([EditorTool? t]) => (t ?? (tool.isInk ? tool : _lastInk)).name;
  String get color => settings.toolColors[inkTool()] ?? _defaultColors[inkTool()]!;
  double get width => settings.toolWidths[inkTool()] ?? _defaultWidths[inkTool()]!;
  double get alpha => switch (inkTool()) {
    'highlighter' => 0.4,
    'pencil' => 0.85,
    _ => 1,
  };

  void select(EditorTool t) {
    if (t == tool) return;
    previous = tool;
    tool = t;
    if (t.isInk) _lastInk = t;
    notifyListeners();
  }

  void setColor(String hex) {
    settings.update((s) => s.toolColors = {...s.toolColors, inkTool(): hex});
    if (!tool.isInk) select(_lastInk);
    notifyListeners();
  }

  void setWidth(double w) {
    settings.update((s) => s.toolWidths = {...s.toolWidths, inkTool(): w});
    notifyListeners();
  }

  void applyPreset(ToolPreset p) {
    final t = EditorTool.values.asNameMap()[p.tool] ?? EditorTool.pen;
    select(t);
    settings.update((s) {
      s.toolColors = {...s.toolColors, p.tool: p.color};
      s.toolWidths = {...s.toolWidths, p.tool: p.width};
    });
    notifyListeners();
  }

  ToolPreset get currentPreset => ToolPreset(inkTool(), color, width);

  void toggleFavourite() {
    final p = currentPreset;
    settings.update((s) {
      s.favourites = s.favourites.contains(p) ? [for (final f in s.favourites) if (f != p) f] : [...s.favourites, p];
    });
    notifyListeners();
  }

  void setEraserMode(EraserMode m) {
    eraserMode = m;
    notifyListeners();
  }

  void setEraserSize(double v) {
    eraserSize = v;
    notifyListeners();
  }

  void setLassoMode(LassoMode m) {
    lassoMode = m;
    notifyListeners();
  }

  void toggleRuler() {
    ruler = !ruler;
    notifyListeners();
  }

  /// Runs a pen-button / pencil-gesture action. Returns true if handled
  /// (actions that need UI, like the colour palette, return false).
  bool runPenAction(PenAction a) {
    switch (a) {
      case PenAction.none:
      case PenAction.undo:
      case PenAction.colorPalette:
        return false;
      case PenAction.toggleEraser:
        select(tool == EditorTool.eraser ? (previous == EditorTool.eraser ? _lastInk : previous) : EditorTool.eraser);
      case PenAction.previousTool:
        select(previous);
      case PenAction.lasso:
        select(tool == EditorTool.lasso ? previous : EditorTool.lasso);
      case PenAction.highlighter:
        select(tool == EditorTool.highlighter ? previous : EditorTool.highlighter);
    }
    return true;
  }
}
