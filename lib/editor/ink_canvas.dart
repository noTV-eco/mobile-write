// The handwriting surface: routes raw pointers (stylus first), manages the
// viewport (pan, pinch zoom to 10x, momentum) and paints committed content
// from the tile cache plus a separate overlay layer for the live stroke, so
// only the overlay repaints while writing.
import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../data/settings.dart';
import '../ink/geometry.dart';
import '../ink/model.dart';
import '../ink/render.dart';
import '../ink/shapes.dart';
import '../ink/stroke_geometry.dart';
import '../l10n/l10n.dart';
import 'editor_controller.dart';
import 'tools.dart';

class PageSlot {
  const PageSlot(this.id, this.rect);
  final String id;
  final Rect rect; // document space
}

enum _Drag { none, move, scale, rotate }

/// Audio playback state shown on the canvas (strokes after the playhead fade).
class PlaybackView {
  const PlaybackView({required this.epochMs, required this.onSeekStroke});

  /// Wall-clock time (epoch ms) the audio playhead corresponds to.
  final int epochMs;
  final void Function(InkStroke stroke) onSeekStroke;
}

class InkCanvas extends StatefulWidget {
  const InkCanvas({
    super.key,
    required this.controller,
    required this.settings,
    this.playback,
    this.presentation = false,
    this.onPenAction,
    this.onConvertToText,
    this.onViewportChanged,
  });

  final EditorController controller;
  final Settings settings;
  final ValueListenable<PlaybackView?>? playback;
  final bool presentation;

  /// Pen button / Apple Pencil actions that need UI (colour palette, undo).
  final void Function(PenAction action)? onPenAction;
  final VoidCallback? onConvertToText;
  final VoidCallback? onViewportChanged;

  @override
  State<InkCanvas> createState() => InkCanvasState();
}

class InkCanvasState extends State<InkCanvas> with TickerProviderStateMixin {
  static const gap = 28.0, margin = 16.0;

  EditorController get c => widget.controller;
  ToolState get tools => c.tools;
  Settings get settings => widget.settings;

  // viewport
  double scale = 1;
  Offset offset = Offset.zero;
  Size view = Size.zero;
  double _fitScale = 1;
  bool _fitted = false;
  List<PageSlot> slots = const [];
  double dpr = 2;

  // input
  final Map<int, Offset> _touches = {};
  final Map<int, Offset> _touchStart = {};
  final Map<int, Duration> _touchTime = {};
  int? _drawPointer;
  PointerDeviceKind? _drawKind;
  bool stylusSeen = false;
  bool _stylusDown = false;
  int _maxTouches = 0;
  bool _gestureMoved = false;
  double? _pinchDist, _pinchScale;
  Offset? _pinchFocalDoc;
  Offset? _panLast;
  Offset _velocity = Offset.zero;
  Duration? _lastMoveTime;
  Ticker? _fling;
  int _hoverButtons = 0;
  Offset? hover; // screen
  bool _hoverStylus = false;

  // active operation
  EditorTool? _opTool;
  String? opPage;
  List<InkPoint> live = [];
  List<InkPoint> predicted = [];
  int _liveStart = 0;
  Duration _lastTs = Duration.zero;
  Timer? _holdTimer;
  Offset? _holdAnchor;
  RecognizedShape? snapped;
  Offset? _lastErase;
  List<Offset> lasso = [];
  Rect? lassoRect;
  _Drag _drag = _Drag.none;
  Offset? _dragStart;
  Offset? tapeStart, tapeEnd;
  bool _rulerLocked = false;
  Duration _downTime = Duration.zero;
  Offset? _downScreen;

  // ruler (document space, relative to the page it was placed on)
  Offset ruler = const Offset(300, 300);
  double rulerAngle = 0;
  static const rulerLength = 520.0, rulerWidth = 64.0;

  // laser
  final List<(Offset, int)> laser = [];
  Ticker? _laserTicker;

  // text editing
  InkObject? _editingObj;
  String? _editingPage;
  final TextEditingController _textCtl = TextEditingController();
  final FocusNode _textFocus = FocusNode();

  static const _pencilChannel = EventChannel('dev.noemt.write/pen_events');
  StreamSubscription<dynamic>? _penSub;

  @override
  void initState() {
    super.initState();
    c.addListener(_onController);
    tools.addListener(_onTools);
    widget.playback?.addListener(_onPlayback);
    _textFocus.addListener(() {
      if (!_textFocus.hasFocus) _finishTextEdit();
    });
    try {
      _penSub = _pencilChannel.receiveBroadcastStream().listen(_onPlatformPen, onError: (_) {});
    } catch (_) {
      // No platform implementation (tests, desktop).
    }
  }

  @override
  void didUpdateWidget(InkCanvas oldWidget) {
    super.didUpdateWidget(oldWidget);
    final old = oldWidget;
    if (old.controller != widget.controller) {
      old.controller.removeListener(_onController);
      old.controller.tools.removeListener(_onTools);
      c.addListener(_onController);
      tools.addListener(_onTools);
      _fitted = false;
    }
    if (old.playback != widget.playback) {
      old.playback?.removeListener(_onPlayback);
      widget.playback?.addListener(_onPlayback);
    }
  }

  @override
  void dispose() {
    c.removeListener(_onController);
    tools.removeListener(_onTools);
    widget.playback?.removeListener(_onPlayback);
    _holdTimer?.cancel();
    _fling?.dispose();
    _laserTicker?.dispose();
    _textCtl.dispose();
    _textFocus.dispose();
    _penSub?.cancel();
    super.dispose();
  }

  void _onController() {
    if (mounted) setState(() {});
  }

  void _onTools() {
    if (mounted) setState(() {});
    c.overlayTick.value++;
  }

  void _onPlayback() => c.contentTick.value++;

  /// Apple Pencil double-tap / squeeze and Android stylus key buttons,
  /// delivered by the platform channel (see MainActivity.kt / AppDelegate.swift).
  void _onPlatformPen(dynamic event) {
    if (event is! Map) return;
    final type = event['type'];
    final action = switch (type) {
      'doubleTap' => settings.pencilDoubleTap,
      'squeeze' => settings.pencilSqueeze,
      'button' => settings.penButton,
      _ => PenAction.none,
    };
    _runPenAction(action);
  }

  void _runPenAction(PenAction a) {
    if (a == PenAction.none) return;
    if (settings.haptics) HapticFeedback.selectionClick();
    if (a == PenAction.undo) {
      c.undo();
      return;
    }
    if (!tools.runPenAction(a)) widget.onPenAction?.call(a);
  }

  // ------------------------------------------------------------ geometry
  void _layout() {
    final ids = c.pageIds;
    var y = margin;
    var maxW = 0.0;
    for (final id in ids) {
      maxW = math.max(maxW, c.pageWidth(id));
    }
    final out = <PageSlot>[];
    for (final id in ids) {
      final w = c.pageWidth(id), h = c.pageHeight(id);
      out.add(PageSlot(id, Rect.fromLTWH((maxW - w) / 2, y, w, h)));
      y += h + gap;
    }
    slots = out;
    if (view.width > 0 && maxW > 0) {
      _fitScale = (view.width - margin * 2) / maxW;
      if (widget.presentation && slots.isNotEmpty) {
        final first = slots.first.rect;
        _fitScale = math.min(_fitScale, (view.height - margin * 2) / first.height);
      }
      if (!_fitted) {
        scale = _fitScale;
        _fitted = true;
        final active = c.activePageId;
        final slot = slots.where((s) => s.id == active).firstOrNull;
        offset = Offset(0, slot == null ? 0 : -slot.rect.top * scale + margin);
      }
      _clamp();
    }
  }

  double get docWidth => slots.isEmpty ? 595 : slots.map((s) => s.rect.right).reduce(math.max);
  double get docHeight => slots.isEmpty ? 842 : slots.last.rect.bottom + margin;
  double get minScale => _fitScale * (widget.presentation ? 1 : 0.35);
  double get maxScale => _fitScale * 10;
  double get zoom => scale / _fitScale;

  void _clamp() {
    final cw = docWidth * scale, ch = docHeight * scale;
    double dx;
    if (cw + margin * 2 <= view.width) {
      dx = (view.width - cw) / 2;
    } else {
      dx = offset.dx.clamp(view.width - cw - margin, margin);
    }
    final minDy = math.min(margin, view.height * 0.5 - ch);
    final dy = offset.dy.clamp(minDy, margin + view.height * 0.25);
    offset = Offset(dx, dy);
  }

  Offset toDoc(Offset screen) => (screen - offset) / scale;
  Offset toScreen(Offset doc) => doc * scale + offset;

  PageSlot? slotAt(Offset doc, {double slop = 0}) {
    for (final s in slots) {
      if (s.rect.inflate(slop).contains(doc)) return s;
    }
    return null;
  }

  PageSlot? slotById(String? id) => id == null ? null : slots.where((s) => s.id == id).firstOrNull;

  Offset toPage(String pageId, Offset screen) {
    final s = slotById(pageId);
    return toDoc(screen) - (s?.rect.topLeft ?? Offset.zero);
  }

  Offset pageToScreen(String pageId, Offset p) => toScreen(p + (slotById(pageId)?.rect.topLeft ?? Offset.zero));

  /// Center of the viewport in page coordinates of the page under it.
  (String, Offset)? viewportCenter() {
    final doc = toDoc(view.center(Offset.zero));
    final slot = slotAt(doc, slop: gap) ?? slotById(c.activePageId);
    if (slot == null) return null;
    return (slot.id, doc - slot.rect.topLeft);
  }

  void jumpToPage(String id, {bool animate = true}) {
    final slot = slotById(id);
    if (slot == null) return;
    setState(() {
      offset = Offset(offset.dx, -slot.rect.top * scale + margin);
      _clamp();
    });
    c.setActivePage(id);
    _viewportChanged();
  }

  void fitWidth() {
    final center = toDoc(view.center(Offset.zero));
    setState(() {
      scale = _fitScale;
      offset = view.center(Offset.zero) - center * scale;
      _clamp();
    });
    _viewportChanged();
  }

  void zoomBy(double factor, [Offset? focal]) {
    final f = focal ?? view.center(Offset.zero);
    final docF = toDoc(f);
    setState(() {
      scale = (scale * factor).clamp(minScale, maxScale);
      offset = f - docF * scale;
      _clamp();
    });
    _viewportChanged();
  }

  void _viewportChanged() {
    c.contentTick.value++;
    c.overlayTick.value++;
    _updateActivePage();
    widget.onViewportChanged?.call();
  }

  void _updateActivePage() {
    if (_drawPointer != null || slots.isEmpty) return;
    final mid = toDoc(Offset(view.width / 2, view.height * 0.4));
    PageSlot? best;
    var bestD = double.infinity;
    for (final s in slots) {
      final d = s.rect.contains(mid) ? 0.0 : (s.rect.center.dy - mid.dy).abs();
      if (d < bestD) {
        bestD = d;
        best = s;
      }
    }
    if (best != null && best.id != c.activePageId && c.selection == null) c.setActivePage(best.id);
    _ensureVisibleLoaded();
  }

  void _ensureVisibleLoaded() {
    final top = toDoc(Offset.zero).dy - 400, bottom = toDoc(Offset(0, view.height)).dy + 400;
    for (final s in slots) {
      if (s.rect.bottom >= top && s.rect.top <= bottom && c.scene(s.id) == null) c.ensureLoaded(s.id);
    }
  }

  // --------------------------------------------------------------- input
  bool _isStylus(PointerEvent e) => e.kind == PointerDeviceKind.stylus || e.kind == PointerDeviceKind.invertedStylus;

  bool _isPalm(PointerEvent e) {
    if (e.kind != PointerDeviceKind.touch) return false;
    final r = math.max(e.radiusMajor, e.size * 50);
    return r > settings.palmRadius;
  }

  bool get _fingersDraw {
    if (widget.presentation) return tools.tool == EditorTool.laser;
    if (tools.tool == EditorTool.hand) return false;
    if (!settings.fingerDrawing) return false;
    if (settings.autoPenOnly && stylusSeen) return false;
    return true;
  }

  void _onDown(PointerDownEvent e) {
    _stopFling();
    if (_editingObj != null) {
      _textFocus.unfocus();
      return;
    }
    final stylus = _isStylus(e);
    if (stylus) {
      if (!stylusSeen) setState(() => stylusSeen = true);
      _stylusDown = true;
      // A pen landing cancels any finger stroke (that was probably the palm).
      if (_drawPointer != null && _drawKind == PointerDeviceKind.touch) _cancelOp();
    }
    if (_drawPointer != null) {
      if (e.kind == PointerDeviceKind.touch && _drawKind == PointerDeviceKind.touch && live.length < 12 && _opTool != null && _opTool!.isInk) {
        // Second finger right after the first: it is a pinch, not a stroke.
        final first = _drawPointer!;
        _cancelOp();
        _touches[first] = _touchStart[first] ?? e.localPosition;
      } else {
        return;
      }
    }
    if (e.kind == PointerDeviceKind.touch) {
      if (_isPalm(e) || _stylusDown) return;
      final rulerHit = tools.ruler && _hitsRuler(e.localPosition);
      if (!rulerHit && _touches.isEmpty && _fingersDraw) {
        _startOp(e);
        _touchStart[e.pointer] = e.localPosition;
        return;
      }
      _touches[e.pointer] = e.localPosition;
      _touchStart[e.pointer] = e.localPosition;
      _touchTime[e.pointer] = e.timeStamp;
      _maxTouches = math.max(_maxTouches, _touches.length);
      _rulerLocked = rulerHit && _touches.length == 1 || (_rulerLocked && _touches.length > 1);
      _resetGesture();
      return;
    }
    if (e.kind == PointerDeviceKind.mouse && e.buttons != kPrimaryMouseButton) {
      _touches[e.pointer] = e.localPosition;
      _resetGesture();
      return;
    }
    _startOp(e);
  }

  void _resetGesture() {
    _pinchDist = null;
    _panLast = null;
    _gestureMoved = false;
    if (_touches.length >= 2) {
      final pts = _touches.values.take(2).toList();
      _pinchDist = (pts[0] - pts[1]).distance;
      _pinchScale = scale;
      _pinchFocalDoc = toDoc((pts[0] + pts[1]) / 2);
      _rulerAngleStart = rulerAngle;
      _pinchAngleStart = math.atan2(pts[1].dy - pts[0].dy, pts[1].dx - pts[0].dx);
    } else if (_touches.length == 1) {
      _panLast = _touches.values.first;
    }
  }

  double _rulerAngleStart = 0, _pinchAngleStart = 0;

  void _onMove(PointerMoveEvent e) {
    if (_touches.containsKey(e.pointer)) {
      _touches[e.pointer] = e.localPosition;
      final start = _touchStart[e.pointer];
      if (start != null && (e.localPosition - start).distance > 10) _gestureMoved = true;
      _gesture(e);
      return;
    }
    if (e.pointer != _drawPointer) return;
    _moveOp(e);
  }

  void _gesture(PointerMoveEvent e) {
    if (_rulerLocked && tools.ruler) {
      final slot = slotById(c.activePageId);
      if (_touches.length == 1) {
        setState(() => ruler += e.localDelta / scale);
      } else if (_touches.length >= 2 && slot != null) {
        final pts = _touches.values.take(2).toList();
        final ang = math.atan2(pts[1].dy - pts[0].dy, pts[1].dx - pts[0].dx);
        var a = _rulerAngleStart + (ang - _pinchAngleStart);
        // Snap to 15 degree steps when close.
        final snap = (a / (math.pi / 12)).roundToDouble() * (math.pi / 12);
        if ((a - snap).abs() < 0.03) a = snap;
        setState(() => rulerAngle = a);
      }
      c.overlayTick.value++;
      return;
    }
    if (_touches.length >= 2 && _pinchDist != null && _pinchDist! > 0) {
      final pts = _touches.values.take(2).toList();
      final focal = (pts[0] + pts[1]) / 2;
      final d = (pts[0] - pts[1]).distance;
      setState(() {
        scale = (_pinchScale! * d / _pinchDist!).clamp(minScale, maxScale);
        offset = focal - _pinchFocalDoc! * scale;
        _clamp();
      });
      _viewportChanged();
    } else if (_touches.length == 1 && _panLast != null) {
      final p = _touches.values.first;
      final delta = p - _panLast!;
      _panLast = p;
      if (_lastMoveTime != null) {
        final dt = (e.timeStamp - _lastMoveTime!).inMicroseconds / 1e6;
        if (dt > 0) _velocity = _velocity * 0.6 + (delta / dt) * 0.4;
      }
      _lastMoveTime = e.timeStamp;
      setState(() {
        offset += delta;
        _clamp();
      });
      _viewportChanged();
    }
  }

  void _onUp(PointerEvent e, {bool cancelled = false}) {
    if (_isStylus(e)) _stylusDown = false;
    if (_touches.containsKey(e.pointer)) {
      final start = _touchStart.remove(e.pointer);
      final t0 = _touchTime.remove(e.pointer);
      _touches.remove(e.pointer);
      if (_touches.isEmpty) {
        final quick = t0 != null && (e.timeStamp - t0) < const Duration(milliseconds: 280);
        if (!cancelled && !_gestureMoved && quick && !_rulerLocked) {
          if (_maxTouches == 2) {
            if (c.undo() && settings.haptics) HapticFeedback.lightImpact();
          } else if (_maxTouches == 3) {
            if (c.redo() && settings.haptics) HapticFeedback.lightImpact();
          } else if (_maxTouches == 1 && start != null) {
            _fingerTap(start);
          }
        } else if (_maxTouches == 1 && _velocity.distance > 300 && !_rulerLocked) {
          _startFling(_velocity);
        }
        _maxTouches = 0;
        _velocity = Offset.zero;
        _lastMoveTime = null;
        _rulerLocked = false;
      } else {
        _resetGesture();
      }
      return;
    }
    if (e.pointer != _drawPointer) return;
    _touchStart.remove(e.pointer);
    if (cancelled) {
      _cancelOp();
    } else {
      _endOp(e);
    }
  }

  void _onHover(PointerHoverEvent e) {
    final stylus = _isStylus(e);
    if (stylus && !stylusSeen) setState(() => stylusSeen = true);
    // S-Pen / USI side button pressed while hovering.
    if (stylus && e.buttons != _hoverButtons) {
      if ((e.buttons & kPrimaryStylusButton) != 0 && (_hoverButtons & kPrimaryStylusButton) == 0) {
        _runPenAction(settings.penButton);
      }
      _hoverButtons = e.buttons;
    }
    hover = e.localPosition;
    _hoverStylus = stylus || e.kind == PointerDeviceKind.mouse;
    c.overlayTick.value++;
  }

  void _onSignal(PointerSignalEvent e) {
    if (e is PointerScrollEvent) {
      final ctrl = HardwareKeyboard.instance.isControlPressed || HardwareKeyboard.instance.isMetaPressed;
      if (ctrl) {
        zoomBy(math.pow(0.998, e.scrollDelta.dy).toDouble(), e.localPosition);
      } else {
        setState(() {
          offset -= e.scrollDelta;
          _clamp();
        });
        _viewportChanged();
      }
    } else if (e is PointerScaleEvent) {
      zoomBy(e.scale, e.localPosition);
    }
  }

  Offset? _panZoomStartOffset;
  double? _panZoomStartScale;
  Offset? _panZoomFocalDoc;

  void _onPanZoomStart(PointerPanZoomStartEvent e) {
    _panZoomStartOffset = offset;
    _panZoomStartScale = scale;
    _panZoomFocalDoc = toDoc(e.localPosition);
  }

  void _onPanZoomUpdate(PointerPanZoomUpdateEvent e) {
    if (_panZoomStartScale == null) return;
    setState(() {
      scale = (_panZoomStartScale! * e.scale).clamp(minScale, maxScale);
      if (e.scale != 1) {
        offset = e.localPosition + e.pan - _panZoomFocalDoc! * scale;
      } else {
        offset = _panZoomStartOffset! + e.pan;
      }
      _clamp();
    });
    _viewportChanged();
  }

  void _startFling(Offset velocity) {
    _stopFling();
    var v = velocity;
    Duration? last;
    _fling = createTicker((elapsed) {
      final dt = last == null ? 0.016 : (elapsed - last!).inMicroseconds / 1e6;
      last = elapsed;
      v = v * math.pow(0.05, dt).toDouble();
      if (v.distance < 20) {
        _stopFling();
        return;
      }
      setState(() {
        offset += v * dt;
        _clamp();
      });
      _viewportChanged();
    })..start();
  }

  void _stopFling() {
    _fling?.dispose();
    _fling = null;
  }

  void _fingerTap(Offset screen) {
    final doc = toDoc(screen);
    final slot = slotAt(doc);
    if (slot == null) {
      c.clearSelection();
      return;
    }
    final p = doc - slot.rect.topLeft;
    final pb = widget.playback?.value;
    if (pb != null) {
      final s = _strokeAt(slot.id, p, 10 / scale);
      if (s != null) pb.onSeekStroke(s);
      return;
    }
    final tape = c.objectAt(slot.id, p, type: 'tape');
    if (tape != null) {
      c.toggleTape(slot.id, tape);
      if (settings.haptics) HapticFeedback.selectionClick();
      return;
    }
    if (tools.tool == EditorTool.lasso) {
      final o = c.objectAt(slot.id, p);
      if (o != null) {
        c.selectObject(slot.id, o.id);
        return;
      }
    }
    if (tools.tool == EditorTool.text) {
      _tapText(slot.id, p);
      return;
    }
    if (c.selection != null) c.clearSelection();
  }

  InkStroke? _strokeAt(String pageId, Offset p, double r) {
    final scene = c.scene(pageId);
    if (scene == null) return null;
    final hits = scene.strokesIn(Rect.fromCircle(center: p, radius: r + 10));
    for (final s in hits.reversed) {
      if (strokeHits(s, p, r)) return s;
    }
    return null;
  }

  bool _hitsRuler(Offset screen) {
    final slot = slotById(c.activePageId);
    if (slot == null) return false;
    final p = toDoc(screen) - slot.rect.topLeft;
    final local = rotatePoint(p, ruler, -rulerAngle);
    return Rect.fromCenter(center: ruler, width: rulerLength, height: rulerWidth).inflate(8).contains(local);
  }

  /// Snaps a point to the ruler edge when the stroke started near it.
  Offset? _rulerEdge(Offset p) {
    if (!tools.ruler) return null;
    final local = rotatePoint(p, ruler, -rulerAngle);
    final half = rulerWidth / 2;
    if ((local.dx - ruler.dx).abs() > rulerLength / 2 + 20) return null;
    final dTop = (local.dy - (ruler.dy - half)).abs(), dBottom = (local.dy - (ruler.dy + half)).abs();
    if (math.min(dTop, dBottom) > 26) return null;
    final edgeY = dTop < dBottom ? ruler.dy - half - 1.5 : ruler.dy + half + 1.5;
    return rotatePoint(Offset(local.dx, edgeY), ruler, rulerAngle);
  }

  bool _onRulerEdge = false;

  EditorTool _toolFor(PointerEvent e) {
    if (widget.presentation) return EditorTool.laser;
    if (e.kind == PointerDeviceKind.invertedStylus) return EditorTool.eraser;
    if (_isStylus(e) && (e.buttons & kPrimaryStylusButton) != 0) {
      switch (settings.penButton) {
        case PenAction.toggleEraser:
          return EditorTool.eraser;
        case PenAction.lasso:
          return EditorTool.lasso;
        case PenAction.highlighter:
          return EditorTool.highlighter;
        default:
          break;
      }
    }
    return tools.tool;
  }

  void _startOp(PointerDownEvent e) {
    final doc = toDoc(e.localPosition);
    final tool = _toolFor(e);
    final slot = slotAt(doc, slop: tool == EditorTool.laser ? 2000 : 0);
    _downTime = e.timeStamp;
    _downScreen = e.localPosition;
    if (tool == EditorTool.hand) {
      _touches[e.pointer] = e.localPosition;
      _touchStart[e.pointer] = e.localPosition;
      _touchTime[e.pointer] = e.timeStamp;
      _maxTouches = 1;
      _resetGesture();
      return;
    }
    if (slot == null) {
      c.clearSelection();
      return;
    }
    final scene = c.scene(slot.id);
    if (scene == null && tool != EditorTool.laser) {
      c.ensureLoaded(slot.id);
      return;
    }
    _drawPointer = e.pointer;
    _drawKind = e.kind;
    _opTool = tool;
    opPage = slot.id;
    c.setActivePage(slot.id);
    final p = doc - slot.rect.topLeft;
    final pb = widget.playback?.value;
    if (pb != null && tool != EditorTool.laser) {
      // Playback: a tap on a stroke seeks; nothing is drawn.
      _opTool = null;
      final s = _strokeAt(slot.id, p, 10 / scale);
      if (s != null) pb.onSeekStroke(s);
      _drawPointer = null;
      return;
    }
    switch (tool) {
      case EditorTool.pen:
      case EditorTool.pencil:
      case EditorTool.marker:
      case EditorTool.highlighter:
      case EditorTool.brush:
        if (c.selection != null) c.clearSelection();
        final edge = _rulerEdge(p);
        _onRulerEdge = edge != null;
        final start = edge ?? p;
        _liveStart = DateTime.now().millisecondsSinceEpoch;
        _lastTs = e.timeStamp;
        snapped = null;
        live = [InkPoint.input(start.dx, start.dy, _pressure(e), e.tilt, c.audioOffsetMs?.call() ?? 0)];
        _armHold(e.localPosition);
      case EditorTool.eraser:
        c.clearSelection();
        _lastErase = p;
        _erase(p, p);
      case EditorTool.lasso:
        final sel = c.selection;
        if (sel != null && sel.pageId == slot.id) {
          final handle = _handleAt(e.localPosition);
          if (handle != _Drag.none) {
            _drag = handle;
            _dragStart = p;
            c.beginTransform();
            return;
          }
        }
        c.clearSelection();
        _drag = _Drag.none;
        lasso = [p];
        lassoRect = tools.lassoMode == LassoMode.rect ? Rect.fromPoints(p, p) : null;
      case EditorTool.tape:
        tapeStart = p;
        tapeEnd = p;
      case EditorTool.laser:
        _addLaser(doc);
      case EditorTool.text:
      case EditorTool.hand:
        break;
    }
    c.overlayTick.value++;
  }

  double _pressure(PointerEvent e) {
    if (_isStylus(e)) {
      final range = e.pressureMax - e.pressureMin;
      if (range <= 0) return 0.5;
      return ((e.pressure - e.pressureMin) / range).clamp(0.0, 1.0);
    }
    return 0.5; // touch and mouse: the width model uses velocity instead
  }

  void _armHold(Offset screen) {
    _holdTimer?.cancel();
    if (!settings.shapeSnap || _onRulerEdge) return;
    _holdAnchor = screen;
    _holdTimer = Timer(const Duration(milliseconds: 550), _trySnap);
  }

  void _trySnap() {
    if (live.length < 4 || snapped != null || opPage == null) return;
    final shape = recognizeShape([for (final p in live) p.offset]);
    if (shape == null) return;
    if (settings.haptics) HapticFeedback.mediumImpact();
    snapped = shape;
    final pressure = live.map((p) => p.pressure).reduce((a, b) => a + b) / live.length;
    live = shapeToPoints(shape.points, pressure: pressure, firstDt: live.first.dt);
    predicted = const [];
    c.overlayTick.value++;
  }

  void _moveOp(PointerMoveEvent e) {
    final page = opPage;
    if (page == null) return;
    final p = toPage(page, e.localPosition);
    switch (_opTool) {
      case EditorTool.pen:
      case EditorTool.pencil:
      case EditorTool.marker:
      case EditorTool.highlighter:
      case EditorTool.brush:
        if (snapped != null) {
          _adjustSnapped(p);
          return;
        }
        final q = _onRulerEdge ? (_rulerEdge(p) ?? p) : p;
        final dt = (e.timeStamp - _lastTs).inMilliseconds;
        _lastTs = e.timeStamp;
        final last = live.last;
        // Skip sub-pixel duplicates but keep pressure changes.
        if ((q - last.offset).distance * scale < 0.35 && (live.length > 1)) return;
        live.add(InkPoint.input(q.dx, q.dy, _pressure(e), e.tilt, dt));
        predicted = predictPoints(live);
        if (_holdAnchor != null && (e.localPosition - _holdAnchor!).distance > 3) _armHold(e.localPosition);
        c.overlayTick.value++;
      case EditorTool.eraser:
        _erase(_lastErase ?? p, p);
        _lastErase = p;
        c.overlayTick.value++;
      case EditorTool.lasso:
        if (_drag != _Drag.none) {
          _dragSelection(p);
        } else if (lassoRect != null) {
          lassoRect = Rect.fromPoints(lasso.first, p);
        } else if ((p - lasso.last).distance * scale > 2) {
          lasso.add(p);
        }
        c.overlayTick.value++;
      case EditorTool.tape:
        tapeEnd = p;
        c.overlayTick.value++;
      case EditorTool.laser:
        _addLaser(toDoc(e.localPosition));
      default:
        break;
    }
    hover = e.localPosition;
  }

  void _adjustSnapped(Offset p) {
    final s = snapped!;
    if (s.kind == 'line' || s.kind == 'arrow') {
      final from = s.points.first;
      final pts = s.kind == 'line' ? [from, p] : arrowPoints(from, p);
      snapped = RecognizedShape(s.kind, pts);
      live = shapeToPoints(pts, pressure: live.first.pressure, firstDt: live.first.dt);
      c.overlayTick.value++;
    }
  }

  void _erase(Offset from, Offset to) {
    final page = opPage!;
    final r = tools.eraserSize / 2 / math.min(1, scale / _fitScale).clamp(0.5, 1);
    if (tools.eraserMode == EraserMode.pixel) {
      c.erasePixels(page, from, to, r);
    } else {
      c.eraseStrokes(page, from, to, r);
    }
  }

  void _endOp(PointerEvent e) {
    final page = opPage;
    final tool = _opTool;
    _holdTimer?.cancel();
    final wasTap = _downScreen != null && (e.localPosition - _downScreen!).distance < 6 && (e.timeStamp - _downTime) < const Duration(milliseconds: 300);
    if (page != null) {
      switch (tool) {
        case EditorTool.pen:
        case EditorTool.pencil:
        case EditorTool.marker:
        case EditorTool.highlighter:
        case EditorTool.brush:
          final tape = wasTap ? c.objectAt(page, live.first.offset, type: 'tape') : null;
          if (tape != null) {
            c.toggleTape(page, tape);
          } else if (live.isNotEmpty) {
            c.addStroke(
              page,
              InkStroke(
                id: newId(),
                tool: tools.inkTool(tool),
                color: tools.settings.toolColors[tool!.name] ?? tools.color,
                alpha: tool == EditorTool.highlighter ? 0.4 : (tool == EditorTool.pencil ? 0.85 : 1),
                width: tools.settings.toolWidths[tool.name] ?? tools.width,
                points: List.unmodifiable(live),
                ts: _liveStart,
                shape: snapped?.kind,
              ),
            );
          }
        case EditorTool.eraser:
          c.endGroup(page);
        case EditorTool.lasso:
          if (_drag != _Drag.none) {
            c.commitTransform();
          } else if (wasTap) {
            final o = c.objectAt(page, lasso.first);
            if (o != null) c.selectObject(page, o.id);
          } else {
            final poly = lassoRect != null ? rectPolygon(lassoRect!) : lasso;
            c.selectLasso(page, poly);
            if (c.selection != null && settings.haptics) HapticFeedback.selectionClick();
          }
        case EditorTool.tape:
          if (tapeStart != null && tapeEnd != null) {
            final r = Rect.fromPoints(tapeStart!, tapeEnd!);
            final existing = c.objectAt(page, tapeStart!, type: 'tape');
            if (wasTap && existing != null) {
              c.toggleTape(page, existing);
            } else if (r.width > 8 || r.height > 8) {
              final rr = r.height < 14 ? Rect.fromCenter(center: r.center, width: r.width, height: 22) : r;
              c.addObject(page, InkObject(id: newId(), type: 'tape', x: rr.left, y: rr.top, w: rr.width, h: rr.height, props: {'hidden': true}), select: false);
            }
          }
        case EditorTool.text:
          if (wasTap) _tapText(page, toPage(page, e.localPosition));
        default:
          break;
      }
    }
    _resetOp();
  }

  void _cancelOp() {
    final page = opPage;
    if (page != null && _opTool == EditorTool.eraser) c.endGroup(page);
    if (_drag != _Drag.none) c.commitTransform();
    _holdTimer?.cancel();
    _resetOp();
  }

  void _resetOp() {
    _drawPointer = null;
    _drawKind = null;
    _opTool = null;
    opPage = null;
    live = [];
    predicted = [];
    snapped = null;
    lasso = [];
    lassoRect = null;
    _drag = _Drag.none;
    tapeStart = tapeEnd = null;
    _lastErase = null;
    _onRulerEdge = false;
    c.overlayTick.value++;
  }

  // ----------------------------------------------------------- selection
  /// Selection box in screen space (with the pending transform's bounds).
  Rect? selectionScreenRect() {
    final sel = c.selection;
    if (sel == null) return null;
    final b = sel.bounds;
    final m = sel.pending;
    final corners = [b.topLeft, b.topRight, b.bottomRight, b.bottomLeft].map((p) => pageToScreen(sel.pageId, m.apply(p))).toList();
    var r = Rect.fromPoints(corners[0], corners[0]);
    for (final p in corners) {
      r = r.expandToInclude(Rect.fromPoints(p, p));
    }
    return r;
  }

  _Drag _handleAt(Offset screen) {
    final r = selectionScreenRect();
    if (r == null) return _Drag.none;
    final box = r.inflate(10);
    if ((screen - box.bottomRight).distance < 28) return _Drag.scale;
    if ((screen - Offset(box.center.dx, box.top - 28)).distance < 28) return _Drag.rotate;
    if (box.contains(screen)) return _Drag.move;
    return _Drag.none;
  }

  void _dragSelection(Offset p) {
    final sel = c.selection;
    if (sel == null || _dragStart == null) return;
    final b = sel.bounds;
    switch (_drag) {
      case _Drag.move:
        final d = p - _dragStart!;
        c.updateTransform(Affine.translate(d.dx, d.dy));
      case _Drag.scale:
        final anchor = b.topLeft;
        final start = (b.bottomRight - anchor).distance;
        final now = (p - anchor).distance;
        final f = start <= 0 ? 1.0 : (now / start).clamp(0.1, 20.0);
        c.updateTransform(Affine.scaleAbout(anchor, f, f));
      case _Drag.rotate:
        final center = b.center;
        final a0 = math.atan2(_dragStart!.dy - center.dy, _dragStart!.dx - center.dx);
        var a1 = math.atan2(p.dy - center.dy, p.dx - center.dx) - a0;
        final snap = (a1 / (math.pi / 4)).roundToDouble() * (math.pi / 4);
        if ((a1 - snap).abs() < 0.06) a1 = snap;
        c.updateTransform(Affine.rotateAbout(center, a1));
      case _Drag.none:
        break;
    }
  }

  // ------------------------------------------------------------- laser
  void _addLaser(Offset doc) {
    laser.add((doc, DateTime.now().millisecondsSinceEpoch));
    _laserTicker ??= createTicker((_) {
      final now = DateTime.now().millisecondsSinceEpoch;
      laser.removeWhere((l) => now - l.$2 > 700);
      c.overlayTick.value++;
      if (laser.isEmpty) {
        _laserTicker?.dispose();
        _laserTicker = null;
      }
    })..start();
    c.overlayTick.value++;
  }

  // --------------------------------------------------------------- text
  void _tapText(String pageId, Offset p) {
    final existing = c.objectAt(pageId, p, type: 'text');
    if (existing != null) {
      _beginTextEdit(pageId, existing);
      return;
    }
    final w = math.min(280.0, c.pageWidth(pageId) - p.dx - 12).clamp(80.0, 600.0);
    final o = InkObject(id: newId(), type: 'text', x: p.dx, y: p.dy - 12, w: w, h: 32, props: {
      'runs': [
        {'text': ''},
      ],
      'font': 'sans',
      'size': 16,
      'color': tools.settings.toolColors['pen'] ?? '#202124',
    });
    _beginTextEdit(pageId, o, isNew: true);
  }

  bool _editingIsNew = false;

  void beginTextEdit(String pageId, InkObject o) => _beginTextEdit(pageId, o);

  void _beginTextEdit(String pageId, InkObject o, {bool isNew = false}) {
    setState(() {
      _editingObj = o;
      _editingPage = pageId;
      _editingIsNew = isNew;
      _textCtl.text = o.text;
    });
    c.clearSelection();
    c.editingTextId = o.id;
    c.scene(pageId)?.lift({o.id}, o.bounds.inflate(4));
    c.contentTick.value++;
    WidgetsBinding.instance.addPostFrameCallback((_) => _textFocus.requestFocus());
  }

  void _finishTextEdit() {
    final o = _editingObj, page = _editingPage;
    if (o == null || page == null) return;
    final text = _textCtl.text;
    c.scene(page)?.drop(o.bounds.inflate(4));
    c.editingTextId = null;
    // Measure the new height.
    final tp = TextPainter(
      text: TextSpan(text: text.isEmpty ? ' ' : text, style: TextStyle(fontSize: o.fontSize, height: 1.25)),
      textDirection: TextDirection.ltr,
    )..layout(maxWidth: o.w);
    final h = math.max(tp.height + 4, o.fontSize * 1.6);
    tp.dispose();
    final runs = o.props['runs'];
    final firstStyle = runs is List && runs.isNotEmpty && runs.first is Map ? (runs.first as Map).cast<String, dynamic>() : <String, dynamic>{};
    final updated = o.copyWith(h: h, props: {...o.props, 'runs': [{...firstStyle, 'text': text}]});
    if (_editingIsNew) {
      if (text.trim().isNotEmpty) c.addObject(page, updated, select: false);
    } else if (text.trim().isEmpty) {
      c.removeObject(page, o);
    } else if (text != o.text || h != o.h) {
      c.replaceObject(page, o, updated);
    }
    setState(() {
      _editingObj = null;
      _editingPage = null;
    });
    c.contentTick.value++;
  }

  // ------------------------------------------------------------- build
  @override
  Widget build(BuildContext context) {
    dpr = MediaQuery.devicePixelRatioOf(context);
    final s = context.s;
    final theme = Theme.of(context);
    return LayoutBuilder(builder: (context, box) {
      final newView = Size(box.maxWidth, box.maxHeight);
      if (newView != view) {
        final hadView = view != Size.zero;
        final centerDoc = hadView ? toDoc(view.center(Offset.zero)) : null;
        final zoomRel = hadView ? zoom : 1.0;
        view = newView;
        _layout();
        if (hadView && centerDoc != null) {
          scale = (_fitScale * zoomRel).clamp(minScale, maxScale);
          offset = view.center(Offset.zero) - centerDoc * scale;
          _clamp();
        }
        WidgetsBinding.instance.addPostFrameCallback((_) => _ensureVisibleLoaded());
      } else {
        _layout();
      }
      final selRect = selectionScreenRect();
      final editing = _editingObj;
      return Semantics(
        label: s.tr('canvas_label', {'page': c.activeIndex + 1, 'count': c.pageIds.length}),
        container: true,
        child: ClipRect(
          child: Listener(
            behavior: HitTestBehavior.opaque,
            onPointerDown: _onDown,
            onPointerMove: _onMove,
            onPointerUp: _onUp,
            onPointerCancel: (e) => _onUp(e, cancelled: true),
            onPointerHover: _onHover,
            onPointerSignal: _onSignal,
            onPointerPanZoomStart: _onPanZoomStart,
            onPointerPanZoomUpdate: _onPanZoomUpdate,
            child: MouseRegion(
              cursor: tools.tool == EditorTool.hand ? SystemMouseCursors.grab : SystemMouseCursors.precise,
              onExit: (_) {
                hover = null;
                c.overlayTick.value++;
              },
              child: Stack(
                children: [
                  Positioned.fill(
                    child: RepaintBoundary(
                      child: CustomPaint(
                        isComplex: true,
                        willChange: false,
                        painter: _ContentPainter(this, theme.brightness == Brightness.dark),
                      ),
                    ),
                  ),
                  Positioned.fill(
                    child: RepaintBoundary(child: CustomPaint(painter: _OverlayPainter(this, theme.colorScheme.primary))),
                  ),
                  if (selRect != null && _drag == _Drag.none && c.selection?.lifted != true && !widget.presentation)
                    _SelectionBar(state: this, rect: selRect),
                  if (editing != null) _textEditor(editing),
                ],
              ),
            ),
          ),
        ),
      );
    });
  }

  Widget _textEditor(InkObject o) {
    final page = _editingPage!;
    final tl = pageToScreen(page, o.rect.topLeft);
    final width = math.max(120.0, o.w * scale);
    return Positioned(
      left: tl.dx.clamp(0, math.max(0, view.width - width)),
      top: tl.dy.clamp(0, math.max(0, view.height - 60)),
      width: width,
      child: Material(
        color: Colors.transparent,
        child: Container(
          decoration: BoxDecoration(
            border: Border.all(color: Theme.of(context).colorScheme.primary, width: 1.5),
            borderRadius: BorderRadius.circular(4),
            color: parseHexColor(c.scene(page)?.page.paper.color ?? '#FFFFFF').withValues(alpha: 0.92),
          ),
          child: TextField(
            controller: _textCtl,
            focusNode: _textFocus,
            maxLines: null,
            autofocus: true,
            style: TextStyle(fontSize: o.fontSize * scale, height: 1.25, color: parseHexColor(o.textColor)),
            decoration: InputDecoration(
              isDense: true,
              border: InputBorder.none,
              hintText: context.s.tr('text_hint'),
              contentPadding: const EdgeInsets.all(2),
            ),
            onTapOutside: (_) => _textFocus.unfocus(),
          ),
        ),
      ),
    );
  }
}

class _ContentPainter extends CustomPainter {
  _ContentPainter(this.st, this.dark) : super(repaint: st.c.contentTick);
  final InkCanvasState st;
  final bool dark;

  @override
  void paint(Canvas canvas, Size size) {
    final c = st.c;
    final scale = st.scale;
    final viewDoc = Rect.fromPoints(st.toDoc(Offset.zero), st.toDoc(Offset(size.width, size.height)));
    final pxPerUnit = scale * st.dpr;
    c.tiles.rasterBudget = 10;
    c.tiles.needsMoreFrames = false;
    final pb = st.widget.playback?.value;
    final shadow = Paint()
      ..color = Colors.black.withValues(alpha: dark ? 0.5 : 0.12)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 6);
    for (final slot in st.slots) {
      final r = slot.rect;
      if (!r.overlaps(viewDoc.inflate(10))) continue;
      final screenRect = Rect.fromPoints(st.toScreen(r.topLeft), st.toScreen(r.bottomRight));
      canvas.drawRect(screenRect.shift(const Offset(0, 2)), shadow);
      canvas.save();
      canvas.translate(st.offset.dx + r.left * scale, st.offset.dy + r.top * scale);
      canvas.scale(scale);
      final visible = viewDoc.shift(-r.topLeft).intersect(Rect.fromLTWH(0, 0, r.width, r.height));
      final scene = c.scene(slot.id);
      if (scene == null) {
        canvas.drawRect(Rect.fromLTWH(0, 0, r.width, r.height), Paint()..color = const Color(0xFFFDFDFB));
      } else if (pb != null) {
        _paintPlayback(canvas, scene, visible, pb.epochMs, c.images);
      } else {
        c.tiles.paint(canvas, scene, visible, pxPerUnit, c.images);
      }
      canvas.restore();
    }
    if (c.tiles.needsMoreFrames) {
      SchedulerBinding.instance.scheduleFrameCallback((_) => c.contentTick.value++);
    }
  }

  void _paintPlayback(Canvas canvas, PageScene scene, Rect visible, int t, ImageSource images) {
    canvas.save();
    canvas.clipRect(visible);
    scene.paintRegion(canvas, visible, images, pxPerUnit: st.scale * st.dpr, includeStrokes: false);
    for (final s in scene.strokesIn(visible)) {
      final end = s.ts + s.durationMs;
      if (s.ts > t) {
        paintStroke(canvas, s, alphaFactor: 0.18);
      } else if (t - end < 1500) {
        paintStroke(canvas, s, overrideColor: const Color(0xFFD81E3A));
      } else {
        paintStroke(canvas, s);
      }
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _ContentPainter old) => true;
}

class _OverlayPainter extends CustomPainter {
  _OverlayPainter(this.st, this.accent) : super(repaint: st.c.overlayTick);
  final InkCanvasState st;
  final Color accent;

  void _inPage(Canvas canvas, String pageId, void Function() f) {
    final slot = st.slotById(pageId);
    if (slot == null) return;
    canvas.save();
    canvas.translate(st.offset.dx + slot.rect.left * st.scale, st.offset.dy + slot.rect.top * st.scale);
    canvas.scale(st.scale);
    f();
    canvas.restore();
  }

  @override
  void paint(Canvas canvas, Size size) {
    final c = st.c;
    final tools = st.tools;
    final px = 1 / st.scale;
    // Selection: lifted items and frame.
    final sel = c.selection;
    if (sel != null) {
      _inPage(canvas, sel.pageId, () {
        if (sel.lifted) {
          final m = sel.pending;
          canvas.save();
          canvas.transform(Float64List.fromList([m.a, m.b, 0, 0, m.c, m.d, 0, 0, 0, 0, 1, 0, m.tx, m.ty, 0, 1]));
          for (final s in c.selectedStrokes()) {
            paintStroke(canvas, s);
          }
          for (final o in c.selectedObjects()) {
            paintObject(canvas, o, c.images);
          }
          canvas.restore();
        }
      });
      final r = st.selectionScreenRect();
      if (r != null) {
        final box = r.inflate(10);
        _dashedRect(canvas, box, accent);
        final handle = Paint()..color = accent;
        final ring = Paint()
          ..color = Colors.white
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2;
        canvas.drawCircle(box.bottomRight, 9, handle);
        canvas.drawCircle(box.bottomRight, 9, ring);
        final rot = Offset(box.center.dx, box.top - 28);
        canvas.drawLine(Offset(box.center.dx, box.top), rot, Paint()..color = accent..strokeWidth = 1.5);
        canvas.drawCircle(rot, 9, handle);
        canvas.drawCircle(rot, 9, ring);
      }
    }
    final page = st.opPage;
    if (page != null) {
      _inPage(canvas, page, () {
        if (st.live.isNotEmpty) {
          final tool = st._opTool!;
          paintLive(
            canvas,
            st.live,
            tools.inkTool(tool),
            tools.settings.toolColors[tool.name] ?? tools.color,
            tool == EditorTool.highlighter ? 0.4 : (tool == EditorTool.pencil ? 0.85 : 1),
            tools.settings.toolWidths[tool.name] ?? tools.width,
            predicted: st.predicted,
          );
        }
        if (st.lasso.isNotEmpty) {
          final path = Path();
          if (st.lassoRect != null) {
            path.addRect(st.lassoRect!);
          } else {
            path.addPolygon(st.lasso, true);
          }
          canvas.drawPath(path, Paint()..color = accent.withValues(alpha: 0.08));
          _dashedPath(canvas, path, accent, px);
        }
        if (st.tapeStart != null && st.tapeEnd != null) {
          canvas.drawRRect(
            RRect.fromRectAndRadius(Rect.fromPoints(st.tapeStart!, st.tapeEnd!), const Radius.circular(3)),
            Paint()..color = const Color(0xCCF2C94C),
          );
        }
      });
    }
    // Ruler.
    if (tools.ruler && c.activePageId != null) {
      _inPage(canvas, c.activePageId!, () => _paintRuler(canvas, px));
    }
    // Eraser / hover cursor.
    final h = st.hover;
    if (h != null && (st._hoverStylus || st.opPage != null)) {
      if (tools.tool == EditorTool.eraser || st._opTool == EditorTool.eraser) {
        final r = tools.eraserSize / 2 * st.scale / math.min(1, st.scale / st._fitScale).clamp(0.5, 1);
        canvas.drawCircle(h, r, Paint()..color = const Color(0x22000000));
        canvas.drawCircle(h, r, Paint()..color = const Color(0x99000000)..style = PaintingStyle.stroke..strokeWidth = 1);
      } else if (tools.tool.isInk && st.opPage == null) {
        canvas.drawCircle(h, math.max(2, tools.width * st.scale / 2), Paint()..color = parseHexColor(tools.color, 0.55));
      }
    }
    // Laser.
    if (st.laser.isNotEmpty) {
      final now = DateTime.now().millisecondsSinceEpoch;
      for (var i = 1; i < st.laser.length; i++) {
        final a = st.laser[i - 1], b = st.laser[i];
        final age = (now - b.$2) / 700;
        canvas.drawLine(
          st.toScreen(a.$1),
          st.toScreen(b.$1),
          Paint()
            ..color = const Color(0xFFFF2D46).withValues(alpha: (1 - age).clamp(0, 1) * 0.85)
            ..strokeWidth = 6
            ..strokeCap = StrokeCap.round
            ..maskFilter = const MaskFilter.blur(BlurStyle.solid, 3),
        );
      }
      final tip = st.toScreen(st.laser.last.$1);
      canvas.drawCircle(tip, 7, Paint()..color = const Color(0xFFFF2D46)..maskFilter = const MaskFilter.blur(BlurStyle.solid, 5));
    }
  }

  void _paintRuler(Canvas canvas, double px) {
    canvas.save();
    canvas.translate(st.ruler.dx, st.ruler.dy);
    canvas.rotate(st.rulerAngle);
    final rect = Rect.fromCenter(center: Offset.zero, width: InkCanvasState.rulerLength, height: InkCanvasState.rulerWidth);
    canvas.drawRRect(RRect.fromRectAndRadius(rect, const Radius.circular(6)), Paint()..color = const Color(0xCCEEF1F6));
    canvas.drawRRect(
      RRect.fromRectAndRadius(rect, const Radius.circular(6)),
      Paint()..color = const Color(0xFF8A94A6)..style = PaintingStyle.stroke..strokeWidth = px,
    );
    final tick = Paint()..color = const Color(0xFF5B6170)..strokeWidth = px;
    // 1 unit = 1/72 in; a mm is 72/25.4 units.
    const mm = 72 / 25.4;
    for (var i = 0; i * mm <= InkCanvasState.rulerLength - 8; i++) {
      final x = rect.left + 4 + i * mm;
      final len = i % 10 == 0 ? 12.0 : (i % 5 == 0 ? 8.0 : 4.0);
      canvas.drawLine(Offset(x, rect.top), Offset(x, rect.top + len), tick);
      canvas.drawLine(Offset(x, rect.bottom), Offset(x, rect.bottom - len), tick);
    }
    final deg = ((st.rulerAngle * 180 / math.pi) % 360 + 360) % 360;
    final tp = TextPainter(
      text: TextSpan(text: '${deg.round()}°', style: const TextStyle(color: Color(0xFF3A4150), fontSize: 13, fontWeight: FontWeight.w600)),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(canvas, Offset(-tp.width / 2, -tp.height / 2));
    tp.dispose();
    canvas.restore();
  }

  void _dashedRect(Canvas canvas, Rect r, Color color) => _dashedPath(canvas, Path()..addRect(r), color, 1);

  void _dashedPath(Canvas canvas, Path path, Color color, double px) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5 * px;
    for (final metric in path.computeMetrics()) {
      var d = 0.0;
      while (d < metric.length) {
        canvas.drawPath(metric.extractPath(d, math.min(d + 6 * px, metric.length)), paint);
        d += 10 * px;
      }
    }
  }

  @override
  bool shouldRepaint(covariant _OverlayPainter old) => true;
}

/// Floating action bar above a selection.
class _SelectionBar extends StatelessWidget {
  const _SelectionBar({required this.state, required this.rect});
  final InkCanvasState state;
  final Rect rect;

  @override
  Widget build(BuildContext context) {
    final s = context.s;
    final c = state.c;
    final cs = Theme.of(context).colorScheme;
    const barH = 52.0;
    final width = math.min(state.view.width - 16, 420.0);
    var top = rect.top - 10 - 40 - barH;
    if (top < 8) top = math.min(rect.bottom + 18, state.view.height - barH - 8);
    final left = (rect.center.dx - width / 2).clamp(8.0, math.max(8.0, state.view.width - width - 8)).toDouble();
    final hasStrokes = c.selection?.strokeIds.isNotEmpty ?? false;
    Widget btn(IconData icon, String key, VoidCallback onTap) => IconButton(
      tooltip: s.tr(key),
      icon: Icon(icon),
      onPressed: () {
        if (state.settings.haptics) HapticFeedback.selectionClick();
        onTap();
      },
    );
    return Positioned(
      left: left,
      top: top,
      width: width,
      height: barH,
      child: Material(
        elevation: 6,
        color: cs.surface,
        shadowColor: Colors.black38,
        borderRadius: BorderRadius.circular(16),
        child: SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 4),
          child: Row(
            children: [
              btn(Icons.delete_outline_rounded, 'delete', c.deleteSelection),
              btn(Icons.copy_all_rounded, 'duplicate', c.duplicateSelection),
              btn(Icons.content_copy_rounded, 'copy', () => c.copySelection()),
              btn(Icons.content_cut_rounded, 'cut', () => c.cutSelection()),
              PopupMenuButton<String>(
                tooltip: s.tr('recolor'),
                icon: const Icon(Icons.palette_outlined),
                onSelected: c.recolorSelection,
                itemBuilder: (_) => [
                  for (final hex in inkPalette)
                    PopupMenuItem(
                      value: hex,
                      child: Row(children: [
                        Icon(Icons.circle, color: parseHexColor(hex)),
                        const SizedBox(width: 12),
                        Text(hex),
                      ]),
                    ),
                ],
              ),
              if (hasStrokes && state.widget.onConvertToText != null)
                btn(Icons.text_snippet_outlined, 'convert_to_text', state.widget.onConvertToText!),
              if (c.selectedObjects().length == 1 && c.selectedObjects().first.type == 'text')
                btn(Icons.edit_note_rounded, 'edit_text', () {
                  final o = c.selectedObjects().first;
                  state.beginTextEdit(c.selection!.pageId, o);
                }),
              btn(Icons.close_rounded, 'done', c.clearSelection),
            ],
          ),
        ),
      ),
    );
  }
}

/// Paints a page thumbnail (used by the sidebar, covers and exports).
ui.Image renderPageImage(PageScene scene, ImageSource images, double targetWidth, {double maxHeight = 4096}) {
  final w = scene.page.paper.size.w;
  final h = scene.height;
  final s = math.min(targetWidth / w, maxHeight / h);
  final rec = ui.PictureRecorder();
  final canvas = Canvas(rec);
  canvas.scale(s);
  scene.paintRegion(canvas, Rect.fromLTWH(0, 0, w, h), images, pxPerUnit: s);
  final pic = rec.endRecording();
  final img = pic.toImageSync(math.max(1, (w * s).round()), math.max(1, (h * s).round()));
  pic.dispose();
  return img;
}
