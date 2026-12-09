// Rendering: strokes, objects, page scenes and the raster tile cache.
//
// Committed content is rasterised into 256 px tiles per zoom level (powers of
// two of device pixels per page unit) and reused across frames, so panning and
// zooming a page with 10k strokes only blits a few dozen images. Only the live
// stroke layer repaints while writing. Tiles touched by an edit are dropped
// and re-rendered from the spatial index (only strokes inside the tile).
import 'dart:collection';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

import 'model.dart';
import 'spatial_index.dart';
import 'stroke_geometry.dart';
import 'templates.dart';

final _pathCache = Expando<Path>('inkPath');

Path strokePath(InkStroke s) => _pathCache[s] ??= outlinePath(strokeSamples(s));

void paintStroke(Canvas canvas, InkStroke s, {double alphaFactor = 1, Color? overrideColor}) {
  final prof = ToolProfile.of(s.tool);
  final alpha = prof.paintAlpha(s) * alphaFactor;
  final paint = Paint()
    ..isAntiAlias = true
    ..style = PaintingStyle.fill
    ..blendMode = prof.blend
    ..color = (overrideColor ?? parseHexColor(s.color)).withValues(alpha: alpha.clamp(0.0, 1.0));
  canvas.drawPath(strokePath(s), paint);
}

/// Live (uncommitted) stroke, including predicted points.
void paintLive(Canvas canvas, List<InkPoint> pts, String tool, String color, double alpha, double width, {List<InkPoint> predicted = const []}) {
  if (pts.isEmpty) return;
  final prof = ToolProfile.of(tool);
  final all = predicted.isEmpty ? pts : [...pts, ...predicted];
  final path = outlinePath(samplesFor(all, width, prof));
  var a = alpha;
  if (prof.pressureAlpha > 0) {
    final mean = pts.fold<double>(0, (s, p) => s + p.pressure) / pts.length;
    a = (alpha * (1 - prof.pressureAlpha + prof.pressureAlpha * mean)).clamp(0.05, 1.0);
  }
  canvas.drawPath(
    path,
    Paint()
      ..blendMode = prof.blend
      ..color = parseHexColor(color, a),
  );
}

/// Resolves images for image objects and page backgrounds. Implementations
/// load asynchronously and call [onChanged] when something new is available.
abstract class ImageSource {
  ui.Image? image(String assetId);

  /// Background raster for a page, ideally at >= [pxPerUnit] resolution.
  ui.Image? background(PageBackground bg, double pxPerUnit);
  Listenable get onChanged;
}

class NoImages implements ImageSource {
  NoImages();
  final _n = ChangeNotifier();
  @override
  ui.Image? image(String assetId) => null;
  @override
  ui.Image? background(PageBackground bg, double pxPerUnit) => null;
  @override
  Listenable get onChanged => _n;
}

class StickerDef {
  const StickerDef(this.icon, this.color);
  final IconData icon;
  final Color color;
}

const stickers = <String, StickerDef>{
  'star': StickerDef(Icons.star_rounded, Color(0xFFF2B400)),
  'check': StickerDef(Icons.check_circle_rounded, Color(0xFF17966A)),
  'heart': StickerDef(Icons.favorite_rounded, Color(0xFFE5484D)),
  'important': StickerDef(Icons.priority_high_rounded, Color(0xFFE5484D)),
  'question': StickerDef(Icons.help_rounded, Color(0xFF3157C8)),
  'idea': StickerDef(Icons.lightbulb_rounded, Color(0xFFF2B400)),
  'flag': StickerDef(Icons.flag_rounded, Color(0xFFD43C52)),
  'pin': StickerDef(Icons.push_pin_rounded, Color(0xFFD43C52)),
  'bookmark': StickerDef(Icons.bookmark_rounded, Color(0xFF3157C8)),
  'smile': StickerDef(Icons.sentiment_satisfied_alt_rounded, Color(0xFFF2B400)),
  'bolt': StickerDef(Icons.bolt_rounded, Color(0xFFE08A00)),
  'arrow': StickerDef(Icons.arrow_forward_rounded, Color(0xFF202124)),
};

void paintObject(Canvas canvas, InkObject o, ImageSource images, {bool revealTape = false}) {
  canvas.save();
  if (o.rot != 0) {
    canvas.translate(o.center.dx, o.center.dy);
    canvas.rotate(o.rot);
    canvas.translate(-o.center.dx, -o.center.dy);
  }
  final r = o.rect;
  switch (o.type) {
    case 'text':
      final runs = o.props['runs'];
      final base = TextStyle(
        color: parseHexColor(o.textColor),
        fontSize: o.fontSize,
        height: 1.25,
        fontFamily: o.props['font'] is String && o.props['font'] != 'sans' ? o.props['font'] as String : null,
      );
      final spans = <TextSpan>[];
      if (runs is List && runs.isNotEmpty) {
        for (final run in runs) {
          if (run is! Map) continue;
          spans.add(TextSpan(
            text: (run['text'] ?? '').toString(),
            style: TextStyle(
              fontWeight: run['bold'] == true ? FontWeight.w700 : null,
              fontStyle: run['italic'] == true ? FontStyle.italic : null,
              decoration: run['underline'] == true ? TextDecoration.underline : null,
              color: run['color'] is String ? parseHexColor(run['color'] as String) : null,
            ),
          ));
        }
      } else {
        spans.add(TextSpan(text: o.text));
      }
      final tp = TextPainter(text: TextSpan(style: base, children: spans), textDirection: TextDirection.ltr)
        ..layout(maxWidth: math.max(8, r.width));
      canvas.save();
      canvas.clipRect(r.inflate(2));
      tp.paint(canvas, r.topLeft);
      canvas.restore();
      tp.dispose();
    case 'image':
      final img = o.assetId == null ? null : images.image(o.assetId!);
      if (img != null) {
        final crop = o.props['crop'];
        var src = Rect.fromLTWH(0, 0, img.width.toDouble(), img.height.toDouble());
        if (crop is Map && crop['x'] is num && crop['y'] is num && crop['w'] is num && crop['h'] is num) {
          src = Rect.fromLTWH(
            (crop['x'] as num).toDouble() * img.width,
            (crop['y'] as num).toDouble() * img.height,
            (crop['w'] as num).toDouble() * img.width,
            (crop['h'] as num).toDouble() * img.height,
          );
        }
        canvas.drawImageRect(img, src, r, Paint()..filterQuality = FilterQuality.medium);
      } else {
        canvas.drawRRect(RRect.fromRectAndRadius(r, const Radius.circular(6)), Paint()..color = const Color(0x14000000));
        _paintIcon(canvas, Icons.image_outlined, r.center, math.min(r.width, r.height) * 0.3, const Color(0x55000000));
      }
    case 'sticker':
      final def = stickers[o.sticker] ?? stickers['star']!;
      final color = o.props['color'] is String ? parseHexColor(o.props['color'] as String) : def.color;
      _paintIcon(canvas, def.icon, r.center, math.min(r.width, r.height), color);
    case 'tape':
      final color = o.props['color'] is String ? parseHexColor(o.props['color'] as String) : const Color(0xFFF2C94C);
      final rr = RRect.fromRectAndRadius(r, const Radius.circular(3));
      if (o.hidden && !revealTape) {
        canvas.drawRRect(rr, Paint()..color = color);
        final stripe = Paint()
          ..color = const Color(0x22FFFFFF)
          ..strokeWidth = 6;
        canvas.save();
        canvas.clipRRect(rr);
        for (var x = r.left - r.height; x < r.right; x += 18) {
          canvas.drawLine(Offset(x, r.bottom), Offset(x + r.height, r.top), stripe);
        }
        canvas.restore();
      } else {
        canvas.drawRRect(
          rr,
          Paint()
            ..color = color.withValues(alpha: 0.9)
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.2,
        );
      }
    case 'link':
      final rr = RRect.fromRectAndRadius(r, Radius.circular(math.min(12, r.height / 2)));
      canvas.drawRRect(rr, Paint()..color = const Color(0x1A3157C8));
      _paintIcon(canvas, Icons.link_rounded, Offset(r.left + r.height / 2, r.center.dy), r.height * 0.55, const Color(0xFF3157C8));
      final label = (o.props['title'] ?? o.props['href'] ?? '').toString();
      final tp = TextPainter(
        text: TextSpan(text: label, style: TextStyle(color: const Color(0xFF3157C8), fontSize: r.height * 0.45)),
        textDirection: TextDirection.ltr,
        maxLines: 1,
        ellipsis: '…',
      )..layout(maxWidth: math.max(4, r.width - r.height - 6));
      tp.paint(canvas, Offset(r.left + r.height, r.center.dy - tp.height / 2));
      tp.dispose();
    default:
      // Unknown object type from a newer client: keep its footprint visible.
      canvas.drawRect(
        r,
        Paint()
          ..color = const Color(0x33000000)
          ..style = PaintingStyle.stroke,
      );
  }
  canvas.restore();
}

void _paintIcon(Canvas canvas, IconData icon, Offset center, double size, Color color) {
  final tp = TextPainter(
    text: TextSpan(
      text: String.fromCharCode(icon.codePoint),
      style: TextStyle(fontFamily: icon.fontFamily, package: icon.fontPackage, fontSize: size, color: color, height: 1),
    ),
    textDirection: TextDirection.ltr,
  )..layout();
  tp.paint(canvas, center - Offset(tp.width / 2, tp.height / 2));
  tp.dispose();
}

/// A page plus derived data (spatial index, dirty regions) for rendering.
class PageScene {
  PageScene(this.page) {
    rebuildIndex();
  }

  final InkPage page;
  final SpatialIndex<InkStroke> index = SpatialIndex();
  int version = 0;

  /// Regions changed since the tile cache last looked (page units); null entry = everything.
  final List<Rect?> dirty = [];

  /// Height used for layout (infinite pages grow).
  double height = 0;

  /// Items currently being dragged/transformed; drawn by the overlay instead.
  final Set<String> lifted = {};

  void lift(Iterable<String> ids, Rect area) {
    lifted.addAll(ids);
    dirty.add(area);
    version++;
  }

  void drop(Rect area) {
    lifted.clear();
    dirty.add(area);
    version++;
  }

  void rebuildIndex() {
    index.clear();
    for (final s in page.strokes) {
      index.insert(s, s.bounds);
    }
    height = page.heightFor();
    version++;
    dirty.add(null);
  }

  /// Keeps the index in sync after an edit and records dirty regions.
  void sync({Iterable<InkStroke> removed = const [], Iterable<InkStroke> added = const [], Iterable<Rect> rects = const []}) {
    for (final s in removed) {
      final b = index.boundsOf(s);
      index.remove(s);
      if (b != null) dirty.add(b);
    }
    for (final s in added) {
      index.insert(s, s.bounds);
      dirty.add(s.bounds);
    }
    dirty.addAll(rects);
    height = page.heightFor();
    version++;
  }

  void invalidateAll() {
    height = page.heightFor();
    version++;
    dirty.add(null);
  }

  /// Strokes overlapping [r], in page z-order.
  List<InkStroke> strokesIn(Rect r) {
    final hits = index.query(r);
    if (hits.isEmpty) return const [];
    if (hits.length == page.strokes.length) return page.strokes;
    final out = <InkStroke>[];
    for (final s in page.strokes) {
      if (hits.contains(s)) out.add(s);
    }
    return out;
  }

  /// Paints everything in [clip] (page units) with the canvas already in page space.
  void paintRegion(Canvas canvas, Rect clip, ImageSource images, {double pxPerUnit = 2, bool revealTape = false, bool includeStrokes = true}) {
    final h = height;
    paintPaper(canvas, page.paper, h, clip);
    final bg = page.background;
    if (bg.type != 'none') {
      final img = images.background(bg, pxPerUnit);
      final pageRect = Rect.fromLTWH(0, 0, page.paper.size.w, page.paper.size.h ?? h);
      if (img != null) {
        canvas.drawImageRect(
          img,
          Rect.fromLTWH(0, 0, img.width.toDouble(), img.height.toDouble()),
          pageRect,
          Paint()..filterQuality = FilterQuality.medium,
        );
      }
    }
    for (final s in includeStrokes ? strokesIn(clip) : const <InkStroke>[]) {
      if (lifted.isNotEmpty && lifted.contains(s.id)) continue;
      paintStroke(canvas, s);
    }
    for (final o in page.objects) {
      if (lifted.contains(o.id) || !o.bounds.inflate(2).overlaps(clip)) continue;
      paintObject(canvas, o, images, revealTape: revealTape);
    }
  }
}

class TileKey {
  const TileKey(this.pageId, this.level, this.x, this.y);
  final String pageId;
  final int level, x, y;
  @override
  bool operator ==(Object other) =>
      other is TileKey && other.pageId == pageId && other.level == level && other.x == x && other.y == y;
  @override
  int get hashCode => Object.hash(pageId, level, x, y);
}

class TileStats {
  int rasterised = 0, blitted = 0, fallbackVector = 0, fallbackScaled = 0, strokesPainted = 0;
  void reset() => rasterised = blitted = fallbackVector = fallbackScaled = strokesPainted = 0;
}

/// LRU cache of rasterised page tiles.
class TileCache {
  TileCache({this.tilePx = 256, this.maxTiles = 160, this.rasterBudget = 8});

  final int tilePx, maxTiles;

  /// Tiles rasterised per frame; the rest use a scaled or vector fallback and
  /// the caller schedules another frame ([needsMoreFrames]).
  int rasterBudget;
  final LinkedHashMap<TileKey, ui.Image> _tiles = LinkedHashMap();
  final Map<String, int> _versions = {};
  final TileStats stats = TileStats();
  bool needsMoreFrames = false;

  int get length => _tiles.length;

  static int levelFor(double pxPerUnit) => (math.log(math.max(pxPerUnit, 1e-3)) / math.ln2).ceil().clamp(-3, 6);
  double unitsPerTile(int level) => tilePx / math.pow(2, level);

  /// Drops tiles overlapping the scene's dirty regions.
  void _consume(PageScene scene) {
    if (_versions[scene.page.id] == scene.version && scene.dirty.isEmpty) return;
    _versions[scene.page.id] = scene.version;
    if (scene.dirty.isEmpty) return;
    if (scene.dirty.contains(null)) {
      evictPage(scene.page.id);
    } else {
      final rects = List<Rect>.from(scene.dirty.whereType<Rect>());
      final doomed = <TileKey>[];
      for (final k in _tiles.keys) {
        if (k.pageId != scene.page.id) continue;
        final u = unitsPerTile(k.level);
        final tr = Rect.fromLTWH(k.x * u, k.y * u, u, u);
        if (rects.any((r) => r.inflate(1).overlaps(tr))) doomed.add(k);
      }
      for (final k in doomed) {
        _tiles.remove(k)?.dispose();
      }
    }
    scene.dirty.clear();
  }

  void evictPage(String pageId) {
    final doomed = _tiles.keys.where((k) => k.pageId == pageId).toList();
    for (final k in doomed) {
      _tiles.remove(k)?.dispose();
    }
  }

  void clear() {
    for (final i in _tiles.values) {
      i.dispose();
    }
    _tiles.clear();
    _versions.clear();
  }

  ui.Image _rasterise(PageScene scene, TileKey k, ImageSource images) {
    final u = unitsPerTile(k.level);
    final scale = tilePx / u;
    final rect = Rect.fromLTWH(k.x * u, k.y * u, u, u);
    final rec = ui.PictureRecorder();
    final c = Canvas(rec);
    c.scale(scale);
    c.translate(-rect.left, -rect.top);
    c.clipRect(rect);
    scene.paintRegion(c, rect, images, pxPerUnit: scale);
    final pic = rec.endRecording();
    final img = pic.toImageSync(tilePx, tilePx);
    pic.dispose();
    stats.rasterised++;
    return img;
  }

  /// Paints [visible] (page units) of [scene]. The canvas must already be in
  /// page space at [pxPerUnit] device pixels per unit.
  void paint(Canvas canvas, PageScene scene, Rect visible, double pxPerUnit, ImageSource images) {
    _consume(scene);
    final pageRect = Rect.fromLTWH(0, 0, scene.page.paper.size.w, scene.height);
    final area = visible.intersect(pageRect);
    if (area.isEmpty) return;
    final level = levelFor(pxPerUnit);
    final u = unitsPerTile(level);
    final x0 = (area.left / u).floor(), x1 = ((area.right - 1e-6) / u).floor();
    final y0 = (area.top / u).floor(), y1 = ((area.bottom - 1e-6) / u).floor();
    final paint = Paint()..filterQuality = FilterQuality.medium;
    for (var ty = y0; ty <= y1; ty++) {
      for (var tx = x0; tx <= x1; tx++) {
        final key = TileKey(scene.page.id, level, tx, ty);
        final dst = Rect.fromLTWH(tx * u, ty * u, u, u);
        final clipDst = dst.intersect(pageRect);
        var img = _tiles.remove(key);
        if (img == null && rasterBudget > 0) {
          img = _rasterise(scene, key, images);
          rasterBudget--;
        }
        if (img != null) {
          _tiles[key] = img; // most recently used
          final src = Rect.fromLTWH(
            (clipDst.left - dst.left) / u * tilePx,
            (clipDst.top - dst.top) / u * tilePx,
            clipDst.width / u * tilePx,
            clipDst.height / u * tilePx,
          );
          canvas.drawImageRect(img, src, clipDst, paint);
          stats.blitted++;
          continue;
        }
        needsMoreFrames = true;
        if (!_paintScaledFallback(canvas, scene.page.id, level, clipDst, paint)) {
          canvas.save();
          canvas.clipRect(clipDst);
          scene.paintRegion(canvas, clipDst, images, pxPerUnit: pxPerUnit);
          canvas.restore();
          stats.fallbackVector++;
          stats.strokesPainted += scene.strokesIn(clipDst).length;
        }
      }
    }
    while (_tiles.length > maxTiles) {
      final first = _tiles.keys.first;
      _tiles.remove(first)?.dispose();
    }
  }

  bool _paintScaledFallback(Canvas canvas, String pageId, int level, Rect dst, Paint paint) {
    for (final dl in const [-1, 1, -2, 2, -3]) {
      final l = level + dl;
      if (l < -3 || l > 6) continue;
      final u = unitsPerTile(l);
      final x0 = (dst.left / u).floor(), x1 = ((dst.right - 1e-6) / u).floor();
      final y0 = (dst.top / u).floor(), y1 = ((dst.bottom - 1e-6) / u).floor();
      final parts = <(ui.Image, Rect)>[];
      var complete = true;
      for (var ty = y0; ty <= y1 && complete; ty++) {
        for (var tx = x0; tx <= x1; tx++) {
          final img = _tiles[TileKey(pageId, l, tx, ty)];
          if (img == null) {
            complete = false;
            break;
          }
          parts.add((img, Rect.fromLTWH(tx * u, ty * u, u, u)));
        }
      }
      if (!complete) continue;
      for (final (img, r) in parts) {
        final part = r.intersect(dst);
        final src = Rect.fromLTWH(
          (part.left - r.left) / u * tilePx,
          (part.top - r.top) / u * tilePx,
          part.width / u * tilePx,
          part.height / u * tilePx,
        );
        canvas.drawImageRect(img, src, part, paint);
      }
      stats.fallbackScaled++;
      return true;
    }
    return false;
  }
}
