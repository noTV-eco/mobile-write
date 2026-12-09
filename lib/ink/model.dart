// Ink format version 1 (see ARCHITECTURE.md). Every class keeps the JSON keys
// it does not understand in `extra` and writes them back unchanged, so a page
// written by a newer client or the web editor survives a round trip here.
import 'dart:convert';
import 'dart:io' show gzip;
import 'dart:math' as math;
import 'dart:ui';

const inkTools = ['pen', 'pencil', 'marker', 'highlighter', 'brush'];
const inkShapes = ['line', 'rect', 'ellipse', 'arrow', 'poly'];
/// Normalises a wire timestamp to an ISO-8601 UTC string. The server sends
/// epoch milliseconds; older or local data uses ISO strings.
String? isoTime(Object? v) {
  if (v is String && v.isNotEmpty) return v;
  if (v is num && v.isFinite) return DateTime.fromMillisecondsSinceEpoch(v.toInt(), isUtc: true).toIso8601String();
  return null;
}

/// Epoch milliseconds for an ISO timestamp (null when unparseable).
int? epochMs(String iso) => DateTime.tryParse(iso)?.millisecondsSinceEpoch;

const objectTypes = ['text', 'image', 'sticker', 'tape', 'link'];

final _random = math.Random.secure();

/// 16 hex chars, collision-safe enough for per-user objects.
String newId() {
  final b = StringBuffer();
  for (var i = 0; i < 4; i++) {
    b.write(_random.nextInt(1 << 16).toRadixString(16).padLeft(4, '0'));
  }
  return b.toString();
}

double _q(num v, double step) => (v / step).roundToDouble() * step;
num _compact(double v) => v == v.roundToDouble() && v.abs() < 1e15 ? v.toInt() : v;

Map<String, dynamic> _extra(Map<String, dynamic> j, Set<String> known) => {
  for (final e in j.entries)
    if (!known.contains(e.key)) e.key: e.value,
};

Color parseHexColor(String hex, [double alpha = 1]) {
  final v = int.tryParse(hex.replaceFirst('#', ''), radix: 16) ?? 0x202124;
  return Color(0xFF000000 | v).withValues(alpha: alpha.clamp(0, 1));
}

String colorToHex(Color c) {
  final v = c.toARGB32() & 0xFFFFFF;
  return '#${v.toRadixString(16).padLeft(6, '0').toUpperCase()}';
}

final _hexColor = RegExp(r'^#[0-9a-fA-F]{6}$');

class InkPoint {
  const InkPoint(this.x, this.y, this.pressure, this.tilt, this.dt, [this.tail = const []]);

  /// Quantised constructor used for live input: 0.01 units, 0.001 pressure/tilt.
  factory InkPoint.input(double x, double y, double pressure, double tilt, int dt) => InkPoint(
    _q(x, 0.01),
    _q(y, 0.01),
    _q(pressure.clamp(0.0, 1.0), 0.001),
    _q(tilt.isFinite ? tilt : 0, 0.001),
    math.max(0, dt),
  );

  final double x, y, pressure, tilt;

  /// Milliseconds since the previous point (first point: offset from page audio t0, or 0).
  final int dt;

  /// Extra array members written by a newer format revision; preserved verbatim.
  final List<dynamic> tail;

  Offset get offset => Offset(x, y);

  List<dynamic> toJson() => [_compact(x), _compact(y), _compact(pressure), _compact(tilt), dt, ...tail];

  factory InkPoint.fromJson(List<dynamic> p) {
    if (p.length < 5 || p.take(5).any((v) => v is! num)) {
      throw const FormatException('Invalid point');
    }
    final v = p.take(5).cast<num>().toList();
    if (v.any((n) => !n.isFinite) || v[2] < 0 || v[2] > 1 || v[4] < 0 || v[4] != v[4].roundToDouble()) {
      throw const FormatException('Invalid point values');
    }
    return InkPoint(
      v[0].toDouble(),
      v[1].toDouble(),
      v[2].toDouble(),
      v[3].toDouble(),
      v[4].toInt(),
      p.length > 5 ? List.unmodifiable(p.sublist(5)) : const [],
    );
  }

  InkPoint moved(double nx, double ny) => InkPoint(_q(nx, 0.01), _q(ny, 0.01), pressure, tilt, dt, tail);
  InkPoint withDt(int ndt) => InkPoint(x, y, pressure, tilt, ndt, tail);

  @override
  bool operator ==(Object other) =>
      other is InkPoint && other.x == x && other.y == y && other.pressure == pressure && other.tilt == tilt && other.dt == dt;

  @override
  int get hashCode => Object.hash(x, y, pressure, tilt, dt);
}

class InkStroke {
  InkStroke({
    required this.id,
    required this.tool,
    required this.color,
    required this.alpha,
    required this.width,
    required this.points,
    required this.ts,
    this.shape,
    this.layer,
    this.extra = const {},
  });

  final String id, tool, color;
  final double alpha, width;
  final List<InkPoint> points;

  /// Epoch milliseconds when the stroke started.
  final int ts;
  final String? shape;
  final int? layer;
  final Map<String, dynamic> extra;

  static const _known = {'id', 't', 'c', 'a', 'w', 'p', 'ts', 'shape', 'layer'};

  late final Rect bounds = _bounds();

  Rect _bounds() {
    if (points.isEmpty) return Rect.zero;
    var l = points.first.x, r = l, t = points.first.y, b = t;
    for (final p in points) {
      if (p.x < l) l = p.x;
      if (p.x > r) r = p.x;
      if (p.y < t) t = p.y;
      if (p.y > b) b = p.y;
    }
    // Widest rendered radius is 1.8 x base width (brush at full pressure).
    return Rect.fromLTRB(l, t, r, b).inflate(width * 0.9 + 1);
  }

  /// Total duration in ms from the first to the last point.
  int get durationMs {
    var d = 0;
    for (var i = 1; i < points.length; i++) {
      d += points[i].dt;
    }
    return d;
  }

  Color get paintColor => parseHexColor(color, alpha);

  Map<String, dynamic> toJson() => {
    ...extra,
    'id': id,
    't': tool,
    'c': color,
    'a': _compact(alpha),
    'w': _compact(width),
    'p': [for (final p in points) p.toJson()],
    'ts': ts,
    if (shape != null) 'shape': shape,
    if (layer != null) 'layer': layer,
  };

  factory InkStroke.fromJson(Map<String, dynamic> j) {
    final tool = j['t'], color = j['c'], alpha = j['a'], width = j['w'];
    if (j['id'] is! String ||
        !inkTools.contains(tool) ||
        color is! String ||
        !_hexColor.hasMatch(color) ||
        alpha is! num ||
        !alpha.isFinite ||
        alpha < 0 ||
        alpha > 1 ||
        width is! num ||
        !width.isFinite ||
        width <= 0 ||
        j['ts'] is! num ||
        j['p'] is! List ||
        (j['shape'] != null && j['shape'] is! String) ||
        (j['layer'] != null && j['layer'] is! num)) {
      throw const FormatException('Invalid stroke');
    }
    return InkStroke(
      id: j['id'] as String,
      tool: tool as String,
      color: color,
      alpha: alpha.toDouble(),
      width: width.toDouble(),
      points: [for (final p in j['p'] as List) InkPoint.fromJson(p as List)],
      ts: (j['ts'] as num).toInt(),
      shape: j['shape'] as String?,
      layer: (j['layer'] as num?)?.toInt(),
      extra: _extra(j, _known),
    );
  }

  InkStroke copyWith({
    String? id,
    String? tool,
    String? color,
    double? alpha,
    double? width,
    List<InkPoint>? points,
    int? ts,
    String? shape,
    bool clearShape = false,
  }) => InkStroke(
    id: id ?? this.id,
    tool: tool ?? this.tool,
    color: color ?? this.color,
    alpha: alpha ?? this.alpha,
    width: width ?? this.width,
    points: points ?? this.points,
    ts: ts ?? this.ts,
    shape: clearShape ? null : (shape ?? this.shape),
    layer: layer,
    extra: extra,
  );
}

/// Placed object (text, image, sticker, tape, link). Type-specific fields live
/// in [props] and are written back verbatim.
class InkObject {
  InkObject({
    required this.id,
    required this.type,
    required this.x,
    required this.y,
    required this.w,
    required this.h,
    this.rot = 0,
    Map<String, dynamic>? props,
  }) : props = props ?? {};

  final String id, type;
  final double x, y, w, h, rot;
  final Map<String, dynamic> props;

  static const _known = {'id', 'type', 'x', 'y', 'w', 'h', 'rot'};

  Rect get rect => Rect.fromLTWH(x, y, w, h);
  Offset get center => rect.center;

  /// Axis-aligned bounds including rotation.
  Rect get bounds {
    if (rot == 0) return rect;
    final c = center, cs = math.cos(rot).abs(), sn = math.sin(rot).abs();
    final hw = (w * cs + h * sn) / 2, hh = (w * sn + h * cs) / 2;
    return Rect.fromLTRB(c.dx - hw, c.dy - hh, c.dx + hw, c.dy + hh);
  }

  // text
  String get text {
    final runs = props['runs'];
    if (runs is List) {
      return runs.map((r) => r is Map ? (r['text'] ?? '').toString() : '').join();
    }
    return (props['text'] ?? '').toString();
  }

  double get fontSize => (props['size'] as num?)?.toDouble() ?? 16;
  String get textColor => props['color'] is String ? props['color'] as String : '#202124';
  String? get assetId => props['assetId'] as String?;
  bool get hidden => props['hidden'] == true;
  String get sticker => (props['sticker'] ?? 'star').toString();

  Map<String, dynamic> toJson() => {
    ...props,
    'id': id,
    'type': type,
    'x': _compact(x),
    'y': _compact(y),
    'w': _compact(w),
    'h': _compact(h),
    'rot': _compact(rot),
  };

  factory InkObject.fromJson(Map<String, dynamic> j) {
    for (final k in ['x', 'y', 'w', 'h']) {
      if (j[k] is! num || !(j[k] as num).isFinite) throw const FormatException('Invalid object');
    }
    if (j['id'] is! String || j['type'] is! String) throw const FormatException('Invalid object');
    final rot = j['rot'];
    return InkObject(
      id: j['id'] as String,
      type: j['type'] as String,
      x: (j['x'] as num).toDouble(),
      y: (j['y'] as num).toDouble(),
      w: (j['w'] as num).toDouble(),
      h: (j['h'] as num).toDouble(),
      rot: rot is num && rot.isFinite ? rot.toDouble() : 0,
      props: _extra(j, _known),
    );
  }

  InkObject copyWith({double? x, double? y, double? w, double? h, double? rot, Map<String, dynamic>? props, String? id}) =>
      InkObject(
        id: id ?? this.id,
        type: type,
        x: x ?? this.x,
        y: y ?? this.y,
        w: w ?? this.w,
        h: h ?? this.h,
        rot: rot ?? this.rot,
        props: props ?? Map.of(this.props),
      );
}

class PaperSize {
  const PaperSize(this.w, this.h);
  final double w;

  /// null = infinite vertical page.
  final double? h;
  bool get infinite => h == null;

  static const a4 = PaperSize(595, 842);
  static const letter = PaperSize(612, 792);
  static const a5 = PaperSize(420, 595);
  static const infiniteA4 = PaperSize(595, null);
  static const presets = {'a4': a4, 'letter': letter, 'a5': a5, 'infinite': infiniteA4};

  String get presetName {
    for (final e in presets.entries) {
      final p = e.value;
      if ((p.w == w && p.h == h) || (!infinite && p.h == w && p.w == h)) return e.key;
    }
    return 'custom';
  }

  bool get landscape => !infinite && w > h!;
  PaperSize get rotated => infinite ? this : PaperSize(h!, w);

  Map<String, dynamic> toJson() => {'w': _compact(w), 'h': h == null ? null : _compact(h!)};

  factory PaperSize.fromJson(Object? j) {
    if (j is Map && j['w'] is num && (j['w'] as num) > 0) {
      final h = j['h'];
      return PaperSize((j['w'] as num).toDouble(), h is num && h > 0 ? h.toDouble() : null);
    }
    return a4;
  }

  @override
  bool operator ==(Object other) => other is PaperSize && other.w == w && other.h == h;
  @override
  int get hashCode => Object.hash(w, h);
}

const paperTemplates = ['blank', 'lined', 'grid', 'dot', 'cornell', 'music', 'checklist', 'planner'];

class Paper {
  Paper({this.template = 'blank', this.size = PaperSize.a4, this.color = '#FFFFFF', this.extra = const {}});
  String template;
  PaperSize size;
  String color;
  final Map<String, dynamic> extra;

  static const _known = {'template', 'size', 'color'};

  Map<String, dynamic> toJson() => {...extra, 'template': template, 'size': size.toJson(), 'color': color};

  factory Paper.fromJson(Object? j) {
    if (j is! Map) return Paper();
    final m = j.cast<String, dynamic>();
    var template = m['template'] is String ? m['template'] as String : 'blank';
    if (template == 'dotted') template = 'dot'; // prototype alias
    final color = m['color'];
    return Paper(
      template: template,
      size: PaperSize.fromJson(m['size']),
      color: color is String && _hexColor.hasMatch(color) ? color : '#FFFFFF',
      extra: _extra(m, _known),
    );
  }

  Paper copy() => Paper(template: template, size: size, color: color, extra: extra);
}

class PageBackground {
  const PageBackground({this.type = 'none', this.assetId, this.pageIndex, this.extra = const {}});
  final String type; // none | pdf | image
  final String? assetId;
  final int? pageIndex;
  final Map<String, dynamic> extra;

  static const none = PageBackground();
  static const _known = {'type', 'assetId', 'pageIndex'};

  Map<String, dynamic> toJson() => {
    ...extra,
    'type': type,
    if (assetId != null) 'assetId': assetId,
    if (pageIndex != null) 'pageIndex': pageIndex,
  };

  factory PageBackground.fromJson(Object? j) {
    if (j is! Map) return none;
    final m = j.cast<String, dynamic>();
    final type = m['type'];
    return PageBackground(
      type: type is String && const ['none', 'pdf', 'image'].contains(type) ? type : 'none',
      assetId: m['assetId'] as String?,
      pageIndex: (m['pageIndex'] as num?)?.toInt(),
      extra: _extra(m, _known),
    );
  }
}

class AudioMark {
  const AudioMark({required this.assetId, required this.startedAt, this.offsetMs = 0, this.extra = const {}});

  /// sha256 of the audio asset.
  final String assetId;

  /// Epoch ms at which this segment of the recording started.
  final int startedAt;

  /// Position inside the asset (ms) that corresponds to [startedAt]. A paused
  /// and resumed recording produces several marks for the same asset.
  final int offsetMs;
  final Map<String, dynamic> extra;

  static const _known = {'assetId', 'startedAt', 'offsetMs'};

  Map<String, dynamic> toJson() => {...extra, 'assetId': assetId, 'startedAt': startedAt, 'offsetMs': offsetMs};

  factory AudioMark.fromJson(Map<String, dynamic> j) {
    if (j['assetId'] is! String || j['startedAt'] is! num) throw const FormatException('Invalid audio mark');
    return AudioMark(
      assetId: j['assetId'] as String,
      startedAt: (j['startedAt'] as num).toInt(),
      offsetMs: (j['offsetMs'] as num?)?.toInt() ?? 0,
      extra: _extra(j, _known),
    );
  }
}

class InkPage {
  InkPage({
    required this.id,
    required this.notebookId,
    this.rev = 0,
    Paper? paper,
    this.background = PageBackground.none,
    List<InkStroke>? strokes,
    List<InkObject>? objects,
    this.recognizedText = '',
    List<AudioMark>? audioMarks,
    String? updatedAt,
    this.extra = const {},
    this.hadAudioMarksKey = false,
  }) : paper = paper ?? Paper(),
       strokes = strokes ?? [],
       objects = objects ?? [],
       audioMarks = audioMarks ?? [],
       updatedAt = updatedAt ?? DateTime.now().toUtc().toIso8601String();

  final String id;
  String notebookId;
  int rev;
  Paper paper;
  PageBackground background;
  final List<InkStroke> strokes;
  final List<InkObject> objects;
  String recognizedText;
  final List<AudioMark> audioMarks;
  String updatedAt;
  final Map<String, dynamic> extra;

  /// Whether the source JSON had `audioMarks` (written back even when empty).
  final bool hadAudioMarksKey;

  static const _known = {
    'id', 'notebookId', 'rev', 'paper', 'background', 'strokes', 'objects', 'recognizedText', 'audioMarks', 'updatedAt',
  };

  String get template => paper.template;
  set template(String v) => paper.template = v;

  void touch() => updatedAt = DateTime.now().toUtc().toIso8601String();

  /// Height of the page; infinite pages grow with their content.
  double heightFor({double minHeight = 842}) {
    final h = paper.size.h;
    if (h != null) return h;
    var bottom = 0.0;
    for (final s in strokes) {
      bottom = math.max(bottom, s.bounds.bottom);
    }
    for (final o in objects) {
      bottom = math.max(bottom, o.bounds.bottom);
    }
    return math.max(minHeight, bottom + 600);
  }

  Rect contentBounds() {
    Rect? r;
    for (final s in strokes) {
      r = r == null ? s.bounds : r.expandToInclude(s.bounds);
    }
    for (final o in objects) {
      r = r == null ? o.bounds : r.expandToInclude(o.bounds);
    }
    return r ?? Rect.zero;
  }

  Map<String, dynamic> toJson() => {
    ...extra,
    'id': id,
    'notebookId': notebookId,
    'rev': rev,
    'paper': paper.toJson(),
    'background': background.toJson(),
    'strokes': [for (final s in strokes) s.toJson()],
    'objects': [for (final o in objects) o.toJson()],
    'recognizedText': recognizedText,
    if (audioMarks.isNotEmpty || hadAudioMarksKey) 'audioMarks': [for (final a in audioMarks) a.toJson()],
    'updatedAt': updatedAt,
  };

  factory InkPage.fromJson(Map<String, dynamic> j) {
    if (j['id'] is! String || j['notebookId'] is! String) throw const FormatException('Invalid page');
    final strokes = j['strokes'], objects = j['objects'], marks = j['audioMarks'];
    if ((strokes != null && strokes is! List) || (objects != null && objects is! List)) {
      throw const FormatException('Invalid page');
    }
    return InkPage(
      id: j['id'] as String,
      notebookId: j['notebookId'] as String,
      rev: (j['rev'] as num?)?.toInt() ?? 0,
      paper: Paper.fromJson(j['paper']),
      background: PageBackground.fromJson(j['background']),
      strokes: [for (final s in (strokes as List?) ?? const []) InkStroke.fromJson((s as Map).cast<String, dynamic>())],
      objects: [for (final o in (objects as List?) ?? const []) InkObject.fromJson((o as Map).cast<String, dynamic>())],
      recognizedText: j['recognizedText'] is String ? j['recognizedText'] as String : '',
      audioMarks: [
        if (marks is List)
          for (final m in marks) AudioMark.fromJson((m as Map).cast<String, dynamic>()),
      ],
      hadAudioMarksKey: j.containsKey('audioMarks'),
      updatedAt: isoTime(j['updatedAt']),
      extra: _extra(j, _known),
    );
  }

  List<int> encode() => gzip.encode(utf8.encode(jsonEncode(toJson())));

  factory InkPage.decode(List<int> data) =>
      InkPage.fromJson((jsonDecode(utf8.decode(gzip.decode(data))) as Map).cast<String, dynamic>());

  InkPage deepCopy({String? id, String? notebookId}) {
    final copy = InkPage.fromJson((jsonDecode(jsonEncode(toJson())) as Map).cast<String, dynamic>());
    if (id == null && notebookId == null) return copy;
    final j = copy.toJson();
    if (id != null) {
      j['id'] = id;
      j['rev'] = 0;
    }
    if (notebookId != null) j['notebookId'] = notebookId;
    return InkPage.fromJson(j);
  }
}
