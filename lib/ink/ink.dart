import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui';

class InkPoint {
  const InkPoint(this.x, this.y, this.pressure, this.tilt, this.dt);
  final double x, y, pressure, tilt;
  final int dt;
  List<num> toJson() => [x, y, pressure, tilt, dt];
  factory InkPoint.fromJson(List<dynamic> p) {
    if (p.length != 5 || p.any((v) => v is! num)) {
      throw const FormatException('Invalid point');
    }
    final values = p.cast<num>();
    if (values.any((v) => !v.isFinite) ||
        values[2] < 0 ||
        values[2] > 1 ||
        values[4] < 0 ||
        values[4] != values[4].roundToDouble()) {
      throw const FormatException('Invalid point values');
    }
    return InkPoint(
      values[0].toDouble(),
      values[1].toDouble(),
      values[2].toDouble(),
      values[3].toDouble(),
      values[4].toInt(),
    );
  }
  Offset get offset => Offset(x, y);
}

class InkStroke {
  const InkStroke({
    required this.id,
    required this.tool,
    required this.color,
    required this.alpha,
    required this.width,
    required this.points,
    required this.ts,
  });
  final String id, tool, color;
  final double alpha, width;
  final List<InkPoint> points;
  final int ts;
  Map<String, dynamic> toJson() => {
    'id': id,
    't': tool,
    'c': color,
    'a': alpha,
    'w': width,
    'p': points.map((p) => p.toJson()).toList(),
    'ts': ts,
  };
  factory InkStroke.fromJson(Map<String, dynamic> j) {
    final tool = j['t'];
    final color = j['c'];
    final alpha = j['a'];
    final width = j['w'];
    if (j['id'] is! String ||
        !const [
          'pen',
          'pencil',
          'marker',
          'highlighter',
          'brush',
        ].contains(tool) ||
        color is! String ||
        !RegExp(r'^#[0-9a-fA-F]{6}$').hasMatch(color) ||
        alpha is! num ||
        !alpha.isFinite ||
        alpha < 0 ||
        alpha > 1 ||
        width is! num ||
        !width.isFinite ||
        width <= 0 ||
        j['ts'] is! int ||
        j['p'] is! List) {
      throw const FormatException('Invalid stroke');
    }
    return InkStroke(
      id: j['id'] as String,
      tool: tool as String,
      color: color,
      alpha: alpha.toDouble(),
      width: width.toDouble(),
      points: (j['p'] as List)
          .map((p) => InkPoint.fromJson(p as List))
          .toList(),
      ts: j['ts'] as int,
    );
  }
  Rect get bounds {
    if (points.isEmpty) return Rect.zero;
    var left = points.first.x, right = left, top = points.first.y, bottom = top;
    for (final p in points) {
      left = math.min(left, p.x);
      right = math.max(right, p.x);
      top = math.min(top, p.y);
      bottom = math.max(bottom, p.y);
    }
    return Rect.fromLTRB(left, top, right, bottom).inflate(width / 2);
  }
}

class InkPage {
  InkPage({
    required this.id,
    required this.notebookId,
    List<InkStroke>? strokes,
    this.template = 'blank',
  }) : strokes = strokes ?? [];
  final String id, notebookId;
  String template;
  final List<InkStroke> strokes;
  Map<String, dynamic> toJson() => {
    'id': id,
    'notebookId': notebookId,
    'rev': 0,
    'paper': {
      'template': template,
      'size': {'w': 595, 'h': 842},
      'color': '#FFFFFF',
    },
    'background': {'type': 'none'},
    'strokes': strokes.map((s) => s.toJson()).toList(),
    'objects': [],
    'recognizedText': '',
    'updatedAt': DateTime.now().toUtc().toIso8601String(),
  };
  List<int> encode() => gzip.encode(utf8.encode(jsonEncode(toJson())));
  factory InkPage.decode(List<int> data) {
    final j =
        jsonDecode(utf8.decode(gzip.decode(data))) as Map<String, dynamic>;
    return InkPage(
      id: j['id'] as String,
      notebookId: j['notebookId'] as String,
      template: ((j['paper'] as Map?)?['template'] as String?) ?? 'blank',
      strokes: (j['strokes'] as List)
          .map((s) => InkStroke.fromJson(s as Map<String, dynamic>))
          .toList(),
    );
  }
}

/// Minimum distance from a point to a stroke segment, including single-point strokes.
bool strokeHits(InkStroke stroke, Offset point, double radius) {
  final ps = stroke.points;
  if (ps.isEmpty || !stroke.bounds.inflate(radius).contains(point)) {
    return false;
  }
  if (ps.length == 1) {
    return (ps.first.offset - point).distance <= radius + stroke.width / 2;
  }
  for (var i = 1; i < ps.length; i++) {
    final a = ps[i - 1].offset, b = ps[i].offset, d = b - a;
    final length2 = d.dx * d.dx + d.dy * d.dy;
    final t = length2 == 0
        ? 0.0
        : (((point.dx - a.dx) * d.dx + (point.dy - a.dy) * d.dy) / length2)
              .clamp(0.0, 1.0);
    if ((point - (a + d * t)).distance <= radius + stroke.width / 2) {
      return true;
    }
  }
  return false;
}

class InkHistory {
  final List<List<InkStroke>> _undo = [], _redo = [];
  void checkpoint(List<InkStroke> current) {
    _undo.add(List.of(current));
    _redo.clear();
  }

  List<InkStroke>? undo(List<InkStroke> current) {
    if (_undo.isEmpty) return null;
    _redo.add(List.of(current));
    return _undo.removeLast();
  }

  List<InkStroke>? redo(List<InkStroke> current) {
    if (_redo.isEmpty) return null;
    _undo.add(List.of(current));
    return _redo.removeLast();
  }
}
