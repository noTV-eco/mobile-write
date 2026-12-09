// Uniform grid index over item bounds. Used by the eraser, lasso, tile
// rasteriser and viewport culling so work scales with what is on screen, not
// with the number of strokes on the page.
import 'dart:math' as math;
import 'dart:ui';

class SpatialIndex<T> {
  SpatialIndex({this.cellSize = 128});

  final double cellSize;
  final Map<int, Set<T>> _cells = {};
  final Map<T, Rect> _bounds = {};

  int get length => _bounds.length;
  Rect? boundsOf(T item) => _bounds[item];

  static int _key(int cx, int cy) => ((cx + 0x8000) & 0xFFFF) << 16 | ((cy + 0x8000) & 0xFFFF);

  void _cellsFor(Rect r, void Function(int key) f) {
    final x0 = (r.left / cellSize).floor(), x1 = (r.right / cellSize).floor();
    final y0 = (r.top / cellSize).floor(), y1 = (r.bottom / cellSize).floor();
    // Pathological bounds (huge stroke) fall back to a capped range.
    if ((x1 - x0) * (y1 - y0) > 40000) {
      for (var cx = math.max(x0, -200); cx <= math.min(x1, 200); cx++) {
        for (var cy = math.max(y0, -200); cy <= math.min(y1, 200); cy++) {
          f(_key(cx, cy));
        }
      }
      return;
    }
    for (var cx = x0; cx <= x1; cx++) {
      for (var cy = y0; cy <= y1; cy++) {
        f(_key(cx, cy));
      }
    }
  }

  void insert(T item, Rect bounds) {
    if (_bounds.containsKey(item)) remove(item);
    _bounds[item] = bounds;
    _cellsFor(bounds, (k) => (_cells[k] ??= <T>{}).add(item));
  }

  void remove(T item) {
    final b = _bounds.remove(item);
    if (b == null) return;
    _cellsFor(b, (k) {
      final set = _cells[k];
      if (set == null) return;
      set.remove(item);
      if (set.isEmpty) _cells.remove(k);
    });
  }

  void clear() {
    _cells.clear();
    _bounds.clear();
  }

  /// Items whose bounds overlap [r] (exact bounds check, no duplicates).
  Set<T> query(Rect r) {
    final out = <T>{};
    _cellsFor(r, (k) {
      final set = _cells[k];
      if (set == null) return;
      for (final item in set) {
        if (!out.contains(item) && _bounds[item]!.overlaps(r)) out.add(item);
      }
    });
    return out;
  }

  Set<T> queryPoint(Offset p, double radius) => query(Rect.fromCircle(center: p, radius: radius));
}
