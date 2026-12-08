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
  List<InkPage> pages = [];
  int pageIndex = 0;
  InkPage? get page => pages.isEmpty ? null : pages[pageIndex];
  final Map<String, InkHistory> _histories = {};
  List<InkPoint> live = [];
  int? drawingPointer;
  int? started, previous;
  bool finger = false, failed = false, stylusNear = false;
  String tool = 'pen', color = '#202124';
  double strokeWidth = 3;
  Future<void> saves = Future.value();
  AppStrings get strings => AppStrings(Localizations.localeOf(context));
  InkHistory get history => _histories.putIfAbsent(page!.id, InkHistory.new);
  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString('local_notebook_v1');
      final legacy = prefs.getString('local_page_v1');
      final List<InkPage> loaded;
      if (raw != null) {
        final saved = jsonDecode(raw) as Map<String, dynamic>;
        loaded = (saved['pages'] as List)
            .map((value) => InkPage.decode(base64Decode(value as String)))
            .toList();
        pageIndex = loaded.isEmpty
            ? 0
            : ((saved['pageIndex'] as num?)?.toInt() ?? 0).clamp(
                0,
                loaded.length - 1,
              );
      } else if (legacy != null) {
        loaded = [InkPage.decode(base64Decode(legacy))];
      } else {
        loaded = [InkPage(id: 'page-1', notebookId: 'local-notebook')];
      }
      if (mounted) {
        setState(() {
          pages = loaded.isEmpty
              ? [InkPage(id: 'page-1', notebookId: 'local-notebook')]
              : loaded;
          pageIndex = pageIndex.clamp(0, pages.length - 1);
          failed = false;
        });
      }
    } catch (_) {
      if (mounted) setState(() => failed = true);
    }
  }

  void save() {
    final snapshot = jsonEncode({
      'version': 1,
      'pageIndex': pageIndex,
      'pages': pages.map((p) => base64Encode(p.encode())).toList(),
    });
    saves = saves
        .then((_) async {
          final prefs = await SharedPreferences.getInstance();
          if (!await prefs.setString('local_notebook_v1', snapshot)) {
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
  bool get eraser => tool == 'eraser';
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
          tool: tool,
          color: color,
          alpha: switch (tool) {
            'highlighter' => 0.3,
            'pencil' => 0.72,
            _ => 1,
          },
          width: tool == 'pencil' ? strokeWidth * 0.75 : strokeWidth,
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

  void selectPage(int index) {
    if (index < 0 || index >= pages.length || index == pageIndex) return;
    setState(() {
      pageIndex = index;
      live = [];
    });
    save();
  }

  void addPage() {
    final next = InkPage(
      id: 'page-${DateTime.now().microsecondsSinceEpoch}',
      notebookId: 'local-notebook',
      template: page?.template ?? 'blank',
    );
    setState(() {
      pages.insert(pageIndex + 1, next);
      pageIndex++;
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
            tooltip: s.tr('add_page'),
            onPressed: page == null ? null : addPage,
            icon: const Icon(Icons.note_add_outlined),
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
                      tooltip: s.tr('previous_page'),
                      onPressed: pageIndex == 0
                          ? null
                          : () => selectPage(pageIndex - 1),
                      icon: const Icon(Icons.chevron_left_rounded),
                    ),
                    Expanded(
                      child: Center(
                        child: Text(
                          '${pageIndex + 1} / ${pages.length}',
                          style: Theme.of(context).textTheme.labelLarge,
                        ),
                      ),
                    ),
                    IconButton(
                      tooltip: s.tr('next_page'),
                      onPressed: pageIndex + 1 >= pages.length
                          ? null
                          : () => selectPage(pageIndex + 1),
                      icon: const Icon(Icons.chevron_right_rounded),
                    ),
                    IconButton(
                      tooltip: s.tr('undo'),
                      onPressed: page == null
                          ? null
                          : () => restore(history.undo(page!.strokes)),
                      icon: const Icon(Icons.undo_rounded),
                    ),
                    IconButton(
                      tooltip: s.tr('redo'),
                      onPressed: page == null
                          ? null
                          : () => restore(history.redo(page!.strokes)),
                      icon: const Icon(Icons.redo_rounded),
                    ),
                  ],
                ),
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  child: Row(
                    children: [
                      for (final entry in <(String, IconData)>[
                        ('pen', Icons.edit_rounded),
                        ('pencil', Icons.draw_rounded),
                        ('highlighter', Icons.highlight_rounded),
                        ('eraser', Icons.auto_fix_normal_rounded),
                      ])
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 2),
                          child: IconButton.filledTonal(
                            tooltip: s.tr(entry.$1),
                            isSelected: tool == entry.$1,
                            onPressed: () => setState(() => tool = entry.$1),
                            icon: Icon(entry.$2),
                          ),
                        ),
                      const SizedBox(width: 4),
                      for (final swatch in const [
                        '#202124',
                        '#3157C8',
                        '#D43C52',
                        '#17966A',
                      ])
                        IconButton(
                          tooltip: s.tr('ink_color'),
                          onPressed: () => setState(() => color = swatch),
                          icon: Icon(
                            Icons.circle,
                            color: Color(
                              int.parse('FF${swatch.substring(1)}', radix: 16),
                            ),
                            size: color == swatch ? 24 : 20,
                          ),
                        ),
                      PopupMenuButton<String>(
                        tooltip: s.tr('paper'),
                        initialValue: page!.template,
                        onSelected: (value) {
                          setState(() => page!.template = value);
                          save();
                        },
                        itemBuilder: (_) => [
                          PopupMenuItem(
                            value: 'blank',
                            child: Text(s.tr('paper_blank')),
                          ),
                          PopupMenuItem(
                            value: 'lined',
                            child: Text(s.tr('paper_lined')),
                          ),
                          PopupMenuItem(
                            value: 'grid',
                            child: Text(s.tr('paper_grid')),
                          ),
                          PopupMenuItem(
                            value: 'dotted',
                            child: Text(s.tr('paper_dotted')),
                          ),
                        ],
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 8,
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(Icons.grid_on_rounded, size: 20),
                              const SizedBox(width: 6),
                              Text(s.tr('paper')),
                            ],
                          ),
                        ),
                      ),
                      PopupMenuButton<double>(
                        tooltip: s.tr('stroke_size'),
                        initialValue: strokeWidth,
                        onSelected: (value) =>
                            setState(() => strokeWidth = value),
                        itemBuilder: (_) => [
                          for (final value in [2.0, 3.0, 5.0, 8.0])
                            PopupMenuItem(
                              value: value,
                              child: Text('${value.toInt()} px'),
                            ),
                        ],
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 8,
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(Icons.line_weight_rounded, size: 20),
                              const SizedBox(width: 6),
                              Text(s.tr('stroke_size')),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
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
                      child: Semantics(
                        label: s.tr('canvas'),
                        image: true,
                        child: SizedBox(
                          width: 595,
                          height: 842,
                          child: CustomPaint(
                            painter: InkPainter(
                              page!,
                              live,
                              color: color,
                              tool: tool,
                              liveWidth: strokeWidth,
                            ),
                          ),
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
  InkPainter(
    this.page,
    this.live, {
    required this.color,
    required this.tool,
    required this.liveWidth,
  });
  final InkPage page;
  final List<InkPoint> live;
  final String color, tool;
  final double liveWidth;
  List<InkStroke> get strokes => page.strokes;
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
    canvas.drawRect(
      Offset.zero & size,
      Paint()..color = const Color(0xfffffefa),
    );
    final guide = Paint()
      ..color = const Color(0xffdce5f2)
      ..strokeWidth = 0.7;
    if (page.template == 'lined') {
      for (double y = 44; y < size.height; y += 28) {
        canvas.drawLine(Offset(36, y), Offset(size.width - 24, y), guide);
      }
      canvas.drawLine(
        Offset(40, 0),
        Offset(40, size.height),
        Paint()
          ..color = const Color(0xfff0c8cc)
          ..strokeWidth = 1,
      );
    } else if (page.template == 'grid') {
      for (double x = 24; x < size.width; x += 24) {
        canvas.drawLine(Offset(x, 0), Offset(x, size.height), guide);
      }
      for (double y = 24; y < size.height; y += 24) {
        canvas.drawLine(Offset(0, y), Offset(size.width, y), guide);
      }
    } else if (page.template == 'dotted') {
      for (double y = 24; y < size.height; y += 24) {
        for (double x = 24; x < size.width; x += 24) {
          canvas.drawCircle(
            Offset(x, y),
            0.8,
            Paint()..color = const Color(0xffcbd4df),
          );
        }
      }
    }
    for (final s in strokes) {
      draw(
        canvas,
        s.points,
        Color(int.parse('FF${s.color.substring(1)}', radix: 16))
            .withValues(alpha: s.alpha),
        s.width,
      );
    }
    draw(
      canvas,
      live,
      Color(int.parse('FF${color.substring(1)}', radix: 16)).withValues(
        alpha: switch (tool) {
          'highlighter' => 0.3,
          'pencil' => 0.72,
          _ => 1,
        },
      ),
      tool == 'pencil' ? liveWidth * 0.75 : liveWidth,
    );
  }

  @override
  bool shouldRepaint(covariant InkPainter oldDelegate) => true;
}
