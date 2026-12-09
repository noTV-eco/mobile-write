// Paper templates painted in page units. Only the part inside [clip] is drawn,
// which keeps infinite pages and zoomed tiles cheap.
import 'dart:math' as math;
import 'dart:ui';

import 'model.dart';

bool isDarkPaper(String hex) => parseHexColor(hex).computeLuminance() < 0.35;

void paintPaper(Canvas canvas, Paper paper, double height, Rect clip) {
  final w = paper.size.w;
  final page = Rect.fromLTWH(0, 0, w, height);
  final area = page.intersect(clip);
  if (area.isEmpty) return;
  canvas.drawRect(area, Paint()..color = parseHexColor(paper.color));
  final dark = isDarkPaper(paper.color);
  final guide = Paint()
    ..color = dark ? const Color(0x33FFFFFF) : const Color(0xFFD5DEEC)
    ..strokeWidth = 0.6;
  final strong = Paint()
    ..color = dark ? const Color(0x55FFFFFF) : const Color(0xFFB9C6DA)
    ..strokeWidth = 0.9;
  final margin = Paint()
    ..color = dark ? const Color(0x66FF8A9A) : const Color(0xFFF0B9C1)
    ..strokeWidth = 0.9;

  void hLines(double start, double step, double left, double right, Paint p) {
    final first = math.max(start, (((area.top - start) / step).floor()) * step + start);
    for (var y = first; y <= area.bottom && y < height; y += step) {
      if (y < area.top) continue;
      canvas.drawLine(Offset(math.max(left, area.left), y), Offset(math.min(right, area.right), y), p);
    }
  }

  void vLines(double start, double step, Paint p) {
    final first = math.max(start, (((area.left - start) / step).floor()) * step + start);
    for (var x = first; x <= area.right && x < w; x += step) {
      if (x < area.left) continue;
      canvas.drawLine(Offset(x, area.top), Offset(x, area.bottom), p);
    }
  }

  switch (paper.template) {
    case 'lined':
      hLines(72, 24, 0, w, guide);
      if (area.left <= 56 && area.right >= 56) canvas.drawLine(Offset(56, area.top), Offset(56, area.bottom), margin);
    case 'grid':
      hLines(18, 18, 0, w, guide);
      vLines(18, 18, guide);
    case 'dot':
      final dot = Paint()..color = dark ? const Color(0x55FFFFFF) : const Color(0xFFB8C3D3);
      const step = 18.0;
      final y0 = math.max(step, (area.top / step).floor() * step);
      final x0 = math.max(step, (area.left / step).floor() * step);
      for (var y = y0; y <= area.bottom && y < height; y += step) {
        for (var x = x0; x <= area.right && x < w; x += step) {
          canvas.drawCircle(Offset(x, y), 0.85, dot);
        }
      }
    case 'cornell':
      const cue = 150.0;
      final summaryTop = paper.size.infinite ? double.infinity : height - 130;
      hLines(96, 24, cue, w, guide);
      final top = Rect.fromLTRB(0, 0, w, 72);
      if (top.overlaps(area)) canvas.drawLine(Offset(area.left, 72), Offset(area.right, 72), strong);
      canvas.drawLine(Offset(cue, math.max(72, area.top)), Offset(cue, math.min(summaryTop, area.bottom)), strong);
      if (summaryTop.isFinite && summaryTop >= area.top && summaryTop <= area.bottom) {
        canvas.drawLine(Offset(area.left, summaryTop), Offset(area.right, summaryTop), strong);
      }
    case 'music':
      const lineGap = 7.0, staffGap = 52.0, top = 64.0, side = 36.0;
      const staffH = lineGap * 4;
      final period = staffH + staffGap;
      final firstStaff = math.max(0, ((area.top - top - staffH) / period).floor());
      for (var s = firstStaff;; s++) {
        final y0 = top + s * period;
        if (y0 > area.bottom || y0 + staffH > height - 24) break;
        for (var l = 0; l < 5; l++) {
          final y = y0 + l * lineGap;
          canvas.drawLine(Offset(math.max(side, area.left), y), Offset(math.min(w - side, area.right), y), strong);
        }
        canvas.drawLine(Offset(side, y0), Offset(side, y0 + staffH), strong);
        canvas.drawLine(Offset(w - side, y0), Offset(w - side, y0 + staffH), strong);
      }
    case 'checklist':
      const row = 32.0, top = 72.0;
      hLines(top + row, row, 40, w - 24, guide);
      final box = Paint()
        ..color = strong.color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1;
      final first = math.max(0, ((area.top - top) / row).floor());
      for (var i = first;; i++) {
        final y = top + i * row;
        if (y > area.bottom || y + row > height - 16) break;
        canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(44, y + 9, 14, 14), const Radius.circular(3)), box);
      }
    case 'planner':
      // Week planner: header band, then 7 day cells (2 columns, last cell = notes).
      const header = 64.0, pad = 24.0;
      final usable = (paper.size.infinite ? 842.0 : height) - header - pad;
      final cellH = usable / 4;
      final colW = (w - pad * 3) / 2;
      final cell = Paint()
        ..color = strong.color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.9;
      canvas.drawLine(Offset(pad, header - 12), Offset(w - pad, header - 12), strong);
      for (var r = 0; r < 4; r++) {
        for (var c = 0; c < 2; c++) {
          final rect = Rect.fromLTWH(pad + c * (colW + pad), header + r * cellH, colW, cellH - 8);
          if (!rect.overlaps(area)) continue;
          canvas.drawRRect(RRect.fromRectAndRadius(rect, const Radius.circular(6)), cell);
          for (var y = rect.top + 28; y < rect.bottom - 6; y += 22) {
            canvas.drawLine(Offset(rect.left + 8, y), Offset(rect.right - 8, y), guide);
          }
        }
      }
    default:
      break;
  }
}
