import 'dart:async';
import 'dart:convert';
import 'dart:ui' as ui;

import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'ink/ink.dart';
import 'l10n/app_strings.dart';
import 'theme.dart';

void main() => runApp(const WriteApp());

class WriteApp extends StatelessWidget {
  const WriteApp({super.key});
  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'noemt Write',
    theme: NoemtTheme.light(),
    darkTheme: NoemtTheme.dark(),
    localizationsDelegates: GlobalMaterialLocalizations.delegates,
    supportedLocales: const [Locale('en'), Locale('de')],
    home: const Editor(),
  );
}

class Editor extends StatefulWidget {
  const Editor({super.key});
  @override
  State<Editor> createState() => _EditorState();
}

class _EditorState extends State<Editor> {
  InkPage? page;
  final history = InkHistory();
  List<InkPoint> live = [];
  int? drawingPointer;
  int? started, previous;
  bool eraser = false, finger = false, failed = false, stylusNear = false;
  Future<void> saves = Future.value();
  AppStrings get strings => AppStrings(Localizations.localeOf(context));
  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString('local_page_v1');
      final loaded = raw == null
          ? InkPage(id: 'local-page', notebookId: 'local-notebook')
          : InkPage.decode(base64Decode(raw));
      if (mounted) {
        setState(() {
          page = loaded;
          failed = false;
        });
      }
    } catch (_) {
      if (mounted) setState(() => failed = true);
    }
  }

  void save() {
    final snapshot = base64Encode(page!.encode());
    saves = saves
        .then((_) async {
          final prefs = await SharedPreferences.getInstance();
          if (!await prefs.setString('local_page_v1', snapshot)) {
            throw StateError('Save failed');
          }
        })
        .catchError((Object error) {
          if (mounted) {
            ScaffoldMessenger.of(
              context,
            ).showSnackBar(SnackBar(content: Text(strings.tr('save_error'))));
          }
        });
  }

  bool isStylus(PointerEvent e) =>
      e.kind == PointerDeviceKind.stylus ||
      e.kind == PointerDeviceKind.invertedStylus;
  void down(PointerDownEvent e) {
    if (drawingPointer != null ||
        (!isStylus(e) &&
            e.kind != PointerDeviceKind.mouse &&
            (!finger || stylusNear))) {
      return;
    }
    if (isStylus(e)) stylusNear = true;
    drawingPointer = e.pointer;
    started = DateTime.now().millisecondsSinceEpoch;
    previous = e.timeStamp.inMilliseconds;
    if (eraser || e.kind == PointerDeviceKind.invertedStylus) {
      history.checkpoint(page!.strokes);
      erase(e.localPosition);
      return;
    }
    setState(() {
      live = [point(e, 0)];
    });
  }

  InkPoint point(PointerEvent e, int dt) => InkPoint(
    e.localPosition.dx,
    e.localPosition.dy,
    e.pressure.clamp(0, 1),
    e.tilt,
    dt,
  );
  void move(PointerMoveEvent e) {
    if (e.pointer != drawingPointer) return;
    if (eraser || e.kind == PointerDeviceKind.invertedStylus) {
      erase(e.localPosition);
      return;
    }
    final ms = e.timeStamp.inMilliseconds;
    setState(() => live.add(point(e, (ms - previous!).clamp(0, 0x7fffffff))));
    previous = ms;
  }

  void erase(Offset pos) {
    setState(() => page!.strokes.removeWhere((s) => strokeHits(s, pos, 8)));
  }

  void end(PointerEvent e, {bool cancel = false}) {
    if (e.pointer != drawingPointer) return;
    if (live.isNotEmpty && !cancel) {
      history.checkpoint(page!.strokes);
      page!.strokes.add(
        InkStroke(
          id: '${started!}-${e.pointer}',
          tool: 'pen',
          color: '#202124',
          alpha: 1,
          width: 3,
          points: List.of(live),
          ts: started!,
        ),
      );
    }
    drawingPointer = null;
    if (isStylus(e)) stylusNear = false;
    setState(() => live = []);
    save();
  }

  void restore(List<InkStroke>? value) {
    if (value == null) return;
    setState(() {
      page!.strokes
        ..clear()
        ..addAll(value);
    });
    save();
  }

  @override
  Widget build(BuildContext context) {
    final s = strings;
    return Scaffold(
      appBar: AppBar(
        title: Text(s.tr('title')),
        actions: [
          IconButton(
            tooltip: s.tr('undo'),
            onPressed: page == null
                ? null
                : () => restore(history.undo(page!.strokes)),
            icon: const Icon(Icons.undo),
          ),
          IconButton(
            tooltip: s.tr('redo'),
            onPressed: page == null
                ? null
                : () => restore(history.redo(page!.strokes)),
            icon: const Icon(Icons.redo),
          ),
          PopupMenuButton<String>(
            onSelected: (v) async {
              if (v == 'finger') {
                setState(() => finger = !finger);
              } else if (v == 'clear' && page != null) {
                final yes = await showDialog<bool>(
                  context: context,
                  builder: (context) => AlertDialog(
                    title: Text(s.tr('confirm_clear')),
                    actions: [
                      TextButton(
                        onPressed: () => Navigator.pop(context, false),
                        child: Text(s.tr('cancel')),
                      ),
                      TextButton(
                        onPressed: () => Navigator.pop(context, true),
                        child: Text(s.tr('clear_action')),
                      ),
                    ],
                  ),
                );
                if (yes == true) {
                  history.checkpoint(page!.strokes);
                  setState(() => page!.strokes.clear());
                  save();
                }
              }
            },
            itemBuilder: (_) => [
              CheckedPopupMenuItem(
                value: 'finger',
                checked: finger,
                child: Text(s.tr('finger')),
              ),
              PopupMenuItem(value: 'clear', child: Text(s.tr('clear'))),
            ],
          ),
        ],
      ),
      body: failed
          ? Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(s.tr('load_error')),
                  TextButton(onPressed: load, child: Text(s.tr('retry'))),
                ],
              ),
            )
          : page == null
          ? Center(
              child: Semantics(
                label: s.tr('loading'),
                child: const CircularProgressIndicator(),
              ),
            )
          : Column(
              children: [
                Row(
                  children: [
                    IconButton(
                      tooltip: s.tr('pen'),
                      isSelected: !eraser,
                      onPressed: () => setState(() => eraser = false),
                      icon: const Icon(Icons.edit),
                    ),
                    IconButton(
                      tooltip: s.tr('eraser'),
                      isSelected: eraser,
                      onPressed: () => setState(() => eraser = true),
                      icon: const Icon(Icons.auto_fix_normal),
                    ),
                  ],
                ),
                Expanded(
                  child: InteractiveViewer(
                    minScale: 0.5,
                    maxScale: 10,
                    constrained: false,
                    panEnabled: !finger,
                    child: Listener(
                      onPointerHover: (e) {
                        if (isStylus(e)) stylusNear = true;
                      },
                      onPointerDown: down,
                      onPointerMove: move,
                      onPointerUp: end,
                      onPointerCancel: (e) => end(e, cancel: true),
                      child: SizedBox(
                        width: 595,
                        height: 842,
                        child: CustomPaint(
                          painter: InkPainter(page!.strokes, live),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
    );
  }
}

class InkPainter extends CustomPainter {
  InkPainter(this.strokes, this.live);
  final List<InkStroke> strokes;
  final List<InkPoint> live;
  void draw(Canvas canvas, List<InkPoint> points, Color color, double width) {
    if (points.isEmpty) return;
    final paint = Paint()
      ..color = color
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..style = PaintingStyle.stroke;
    if (points.length == 1) {
      paint.strokeWidth = width;
      canvas.drawPoints(ui.PointMode.points, [points.first.offset], paint);
      return;
    }
    for (var i = 1; i < points.length; i++) {
      final a = points[i - 1], b = points[i];
      paint.strokeWidth = width * (0.4 + 0.6 * ((a.pressure + b.pressure) / 2));
      canvas.drawLine(a.offset, b.offset, paint);
    }
  }

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(Offset.zero & size, Paint()..color = Colors.white);
    for (final s in strokes) {
      draw(
        canvas,
        s.points,
        Color(int.parse('FF${s.color.substring(1)}', radix: 16))
            .withValues(alpha: s.alpha),
        s.width,
      );
    }
    draw(canvas, live, const Color(0xff202124), 3);
  }

  @override
  bool shouldRepaint(covariant InkPainter oldDelegate) => true;
}
