// Decodes image assets and rasterises PDF background pages on demand, at a
// resolution matching the zoom level (re-rasterised when zooming in).
import 'dart:async';
import 'dart:collection';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

import '../data/local_store.dart';
import '../ink/model.dart';
import '../ink/render.dart';
import '../pdf/pdf_engine.dart';

class AssetImages extends ChangeNotifier implements ImageSource {
  AssetImages(this.store, this.pdf, {this.maxImages = 48});

  final LocalStore store;
  final PdfEngine pdf;
  final int maxImages;

  /// Fetches an asset that is not on the device yet (wired to sync).
  Future<bool> Function(String assetId)? download;

  final LinkedHashMap<String, ui.Image> _images = LinkedHashMap();
  final Set<String> _pending = {};
  final Set<String> _failed = {};
  final LinkedHashMap<String, Uint8List> _pdfBytes = LinkedHashMap();

  @override
  Listenable get onChanged => this;

  void _put(String key, ui.Image img) {
    _images.remove(key)?.dispose();
    _images[key] = img;
    while (_images.length > maxImages) {
      _images.remove(_images.keys.first)?.dispose();
    }
    notifyListeners();
  }

  ui.Image? _get(String key) {
    final img = _images.remove(key);
    if (img != null) _images[key] = img;
    return img;
  }

  Future<Uint8List?> _bytes(String assetId) async {
    var f = store.assetFile(assetId);
    if (!await f.exists()) {
      final dl = download;
      if (dl == null || !await dl(assetId)) return null;
      f = store.assetFile(assetId);
      if (!await f.exists()) return null;
    }
    return f.readAsBytes();
  }

  @override
  ui.Image? image(String assetId) {
    final key = 'img:$assetId';
    final img = _get(key);
    if (img != null || _pending.contains(key) || _failed.contains(key)) return img;
    _pending.add(key);
    () async {
      try {
        final bytes = await _bytes(assetId);
        if (bytes == null) {
          _failed.add(key);
          return;
        }
        final codec = await ui.instantiateImageCodec(bytes, targetWidth: null);
        final frame = await codec.getNextFrame();
        // Cap very large photos at 2048 px for memory.
        var image = frame.image;
        if (math.max(image.width, image.height) > 2048) {
          final s = 2048 / math.max(image.width, image.height);
          final c2 = await ui.instantiateImageCodec(bytes, targetWidth: (image.width * s).round());
          image.dispose();
          image = (await c2.getNextFrame()).image;
        }
        _put(key, image);
      } catch (_) {
        _failed.add(key);
      } finally {
        _pending.remove(key);
      }
    }();
    return null;
  }

  static int _bucket(double pxPerUnit) => pxPerUnit <= 1.5 ? 1 : (pxPerUnit <= 3 ? 2 : (pxPerUnit <= 6 ? 4 : 8));

  @override
  ui.Image? background(PageBackground bg, double pxPerUnit) {
    final id = bg.assetId;
    if (id == null) return null;
    if (bg.type == 'image') return image(id);
    if (bg.type != 'pdf') return null;
    final page = bg.pageIndex ?? 0;
    final want = _bucket(pxPerUnit);
    // Best available resolution right now.
    ui.Image? best;
    for (final b in const [8, 4, 2, 1]) {
      final img = _get('pdf:$id:$page:$b');
      if (img != null) {
        best = img;
        if (b >= want) break;
      }
    }
    final key = 'pdf:$id:$page:$want';
    if (_get(key) == null && !_pending.contains(key) && !_failed.contains(key)) {
      _pending.add(key);
      () async {
        try {
          var bytes = _pdfBytes.remove(id);
          bytes ??= await _bytes(id);
          if (bytes == null) {
            _failed.add(key);
            return;
          }
          _pdfBytes[id] = bytes;
          while (_pdfBytes.length > 3) {
            _pdfBytes.remove(_pdfBytes.keys.first);
          }
          // 72 dpi == 1 px per unit; cap at ~4096 px on the long side.
          final img = await pdf.renderPage(bytes, page, math.min(72.0 * want, 72.0 * 4096 / 842));
          if (img == null) {
            _failed.add(key);
          } else {
            _put(key, img);
          }
        } catch (_) {
          _failed.add(key);
        } finally {
          _pending.remove(key);
        }
      }();
    }
    return best;
  }

  /// Forgets failures (e.g. after an asset finished downloading).
  void retryFailed() {
    _failed.clear();
    notifyListeners();
  }

  @override
  void dispose() {
    for (final i in _images.values) {
      i.dispose();
    }
    _images.clear();
    super.dispose();
  }
}
