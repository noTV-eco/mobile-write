import 'dart:async';
import 'dart:collection';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

import '../app_services.dart';
import '../ink/model.dart';
import '../ink/render.dart';
import '../ink/templates.dart';

/// Renders small page previews, cached by page id + updatedAt.
class ThumbnailCache {
  ThumbnailCache._();
  static final instance = ThumbnailCache._();
  final LinkedHashMap<String, ui.Image> _cache = LinkedHashMap();

  ui.Image? get(String key) {
    final v = _cache.remove(key);
    if (v != null) _cache[key] = v;
    return v;
  }

  void put(String key, ui.Image img) {
    _cache.remove(key)?.dispose();
    _cache[key] = img;
    while (_cache.length > 80) {
      _cache.remove(_cache.keys.first)?.dispose();
    }
  }

  void clear() {
    for (final i in _cache.values) {
      i.dispose();
    }
    _cache.clear();
  }
}

ui.Image renderThumb(InkPage page, ImageSource images, double width) {
  final scene = PageScene(page);
  final w = page.paper.size.w;
  final h = page.paper.size.infinite ? w * 1.414 : scene.height;
  final s = width / w;
  final rec = ui.PictureRecorder();
  final canvas = Canvas(rec);
  canvas.scale(s);
  canvas.clipRect(Rect.fromLTWH(0, 0, w, h));
  scene.paintRegion(canvas, Rect.fromLTWH(0, 0, w, h), images, pxPerUnit: s);
  final pic = rec.endRecording();
  final img = pic.toImageSync(width.round().clamp(1, 2048), (h * s).round().clamp(1, 4096));
  pic.dispose();
  return img;
}

class PageThumbnail extends StatefulWidget {
  const PageThumbnail({super.key, required this.pageId, this.width = 160, this.fit = BoxFit.cover, this.version = ''});
  final String pageId;
  final double width;
  final BoxFit fit;

  /// Changes (e.g. updatedAt) force a re-render.
  final String version;

  @override
  State<PageThumbnail> createState() => _PageThumbnailState();
}

class _PageThumbnailState extends State<PageThumbnail> {
  ui.Image? _img;
  String? _key;
  AppServices? _services;
  bool _missing = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_services == null) {
      _services = context.services;
      _services!.images.addListener(_onImages);
    }
    _load();
  }

  @override
  void didUpdateWidget(PageThumbnail oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.pageId != widget.pageId || oldWidget.version != widget.version) _load();
  }

  @override
  void dispose() {
    _services?.images.removeListener(_onImages);
    super.dispose();
  }

  bool _hasAssets = false;
  void _onImages() {
    if (_hasAssets) _load(force: true);
  }

  Future<void> _load({bool force = false}) async {
    final s = _services!;
    final page = await s.store.loadPage(widget.pageId);
    if (!mounted) return;
    if (page == null) {
      setState(() => _missing = true);
      return;
    }
    _hasAssets = page.background.type != 'none' || page.objects.any((o) => o.type == 'image');
    final key = '${page.id}@${page.updatedAt}@${widget.width.round()}';
    final cached = force ? null : ThumbnailCache.instance.get(key);
    if (cached != null) {
      setState(() {
        _img = cached;
        _key = key;
      });
      return;
    }
    if (_key == key && !force) return;
    await Future<void>.delayed(Duration.zero);
    if (!mounted) return;
    final img = renderThumb(page, s.images, widget.width * MediaQuery.devicePixelRatioOf(context).clamp(1, 2.5));
    ThumbnailCache.instance.put(key, img);
    setState(() {
      _img = img;
      _key = key;
      _missing = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final img = _img;
    if (img == null) {
      return Container(color: _missing ? Theme.of(context).colorScheme.surfaceContainerHighest : const Color(0xFFFDFDFB));
    }
    return RawImage(image: img, fit: widget.fit, alignment: Alignment.topCenter, filterQuality: FilterQuality.medium);
  }
}

/// Small preview of a paper template (used in pickers).
class TemplatePreview extends StatelessWidget {
  const TemplatePreview({super.key, required this.template, this.color = '#FFFFFF', this.landscape = false});
  final String template, color;
  final bool landscape;
  @override
  Widget build(BuildContext context) => CustomPaint(painter: _TemplatePainter(template, color, landscape));
}

class _TemplatePainter extends CustomPainter {
  _TemplatePainter(this.template, this.color, this.landscape);
  final String template, color;
  final bool landscape;
  @override
  void paint(Canvas canvas, Size size) {
    final paper = Paper(template: template, color: color, size: landscape ? PaperSize.a4.rotated : PaperSize.a4);
    final s = size.width / paper.size.w;
    canvas.save();
    canvas.scale(s);
    paintPaper(canvas, paper, paper.size.h!, Rect.fromLTWH(0, 0, paper.size.w, paper.size.h!));
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _TemplatePainter old) => old.template != template || old.color != color;
}
