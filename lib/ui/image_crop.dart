// Crop dialog for inserted images. Returns the crop rectangle in normalised
// image coordinates (0..1); the original bytes are stored untouched and the
// crop travels as Ink object metadata, so it can be changed later.
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

import '../l10n/l10n.dart';
import '../theme.dart';

Future<Rect?> showImageCrop(BuildContext context, ui.Image image, {Rect initial = const Rect.fromLTWH(0, 0, 1, 1)}) {
  return Navigator.of(context).push<Rect>(
    MaterialPageRoute(fullscreenDialog: true, builder: (_) => ImageCropScreen(image: image, initial: initial)),
  );
}

class ImageCropScreen extends StatefulWidget {
  const ImageCropScreen({super.key, required this.image, this.initial = const Rect.fromLTWH(0, 0, 1, 1)});
  final ui.Image image;
  final Rect initial;
  @override
  State<ImageCropScreen> createState() => _ImageCropScreenState();
}

enum _Handle { move, tl, tr, bl, br }

/// Applies a drag on [handle] by the normalised delta [d], keeping a minimum
/// size of [minSize] and the rectangle inside the unit square.
Rect dragCrop(Rect r, Offset d, String handle, {double minSize = 0.05}) {
  double l = r.left, t = r.top, rr = r.right, b = r.bottom;
  switch (handle) {
    case 'move':
      final dx = d.dx.clamp(-l, 1 - rr), dy = d.dy.clamp(-t, 1 - b);
      return r.shift(Offset(dx, dy));
    case 'tl':
      l = (l + d.dx).clamp(0.0, rr - minSize);
      t = (t + d.dy).clamp(0.0, b - minSize);
    case 'tr':
      rr = (rr + d.dx).clamp(l + minSize, 1.0);
      t = (t + d.dy).clamp(0.0, b - minSize);
    case 'bl':
      l = (l + d.dx).clamp(0.0, rr - minSize);
      b = (b + d.dy).clamp(t + minSize, 1.0);
    case 'br':
      rr = (rr + d.dx).clamp(l + minSize, 1.0);
      b = (b + d.dy).clamp(t + minSize, 1.0);
  }
  return Rect.fromLTRB(l, t, rr, b);
}

class _ImageCropScreenState extends State<ImageCropScreen> {
  late Rect crop = widget.initial;
  _Handle? _active;

  @override
  Widget build(BuildContext context) {
    final s = context.s;
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        title: Text(s.tr('crop_image')),
        leading: IconButton(tooltip: s.tr('cancel'), icon: const Icon(Icons.close_rounded), onPressed: () => Navigator.pop(context)),
        actions: [
          IconButton(
            tooltip: s.tr('reset'),
            icon: const Icon(Icons.crop_free_rounded),
            onPressed: () => setState(() => crop = const Rect.fromLTWH(0, 0, 1, 1)),
          ),
          Padding(
            padding: const EdgeInsets.only(right: Space.sm),
            child: FilledButton(onPressed: () => Navigator.pop(context, crop), child: Text(s.tr('insert'))),
          ),
        ],
      ),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(Space.xl),
          child: LayoutBuilder(builder: (context, box) {
            final iw = widget.image.width.toDouble(), ih = widget.image.height.toDouble();
            final scale = math.min(box.maxWidth / iw, box.maxHeight / ih);
            final size = Size(iw * scale, ih * scale);
            Rect toScreen(Rect r) => Rect.fromLTRB(r.left * size.width, r.top * size.height, r.right * size.width, r.bottom * size.height);
            _Handle hit(Offset p) {
              final sr = toScreen(crop);
              const grab = 32.0;
              if ((p - sr.topLeft).distance < grab) return _Handle.tl;
              if ((p - sr.topRight).distance < grab) return _Handle.tr;
              if ((p - sr.bottomLeft).distance < grab) return _Handle.bl;
              if ((p - sr.bottomRight).distance < grab) return _Handle.br;
              return _Handle.move;
            }

            return Center(
              child: SizedBox.fromSize(
                size: size,
                child: Semantics(
                  label: s.tr('crop_area'),
                  child: GestureDetector(
                    onPanStart: (d) => _active = hit(d.localPosition),
                    onPanUpdate: (d) => setState(() {
                      crop = dragCrop(crop, Offset(d.delta.dx / size.width, d.delta.dy / size.height), _active!.name);
                    }),
                    onPanEnd: (_) => _active = null,
                    child: CustomPaint(painter: _CropPainter(widget.image, toScreen(crop))),
                  ),
                ),
              ),
            );
          }),
        ),
      ),
    );
  }
}

class _CropPainter extends CustomPainter {
  _CropPainter(this.image, this.crop);
  final ui.Image image;
  final Rect crop;

  @override
  void paint(Canvas canvas, Size size) {
    final src = Rect.fromLTWH(0, 0, image.width.toDouble(), image.height.toDouble());
    canvas.drawImageRect(image, src, Offset.zero & size, Paint()..filterQuality = FilterQuality.medium);
    final shade = Path()
      ..fillType = PathFillType.evenOdd
      ..addRect(Offset.zero & size)
      ..addRect(crop);
    canvas.drawPath(shade, Paint()..color = Colors.black.withValues(alpha: 0.55));
    final line = Paint()
      ..color = Colors.white
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2;
    canvas.drawRect(crop, line);
    final thin = Paint()
      ..color = Colors.white54
      ..strokeWidth = 1;
    for (var i = 1; i < 3; i++) {
      final x = crop.left + crop.width * i / 3, y = crop.top + crop.height * i / 3;
      canvas.drawLine(Offset(x, crop.top), Offset(x, crop.bottom), thin);
      canvas.drawLine(Offset(crop.left, y), Offset(crop.right, y), thin);
    }
    final dot = Paint()..color = Colors.white;
    for (final c in [crop.topLeft, crop.topRight, crop.bottomLeft, crop.bottomRight]) {
      canvas.drawCircle(c, 9, dot);
    }
  }

  @override
  bool shouldRepaint(_CropPainter old) => old.crop != crop || old.image != image;
}
