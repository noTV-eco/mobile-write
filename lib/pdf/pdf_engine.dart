// PDF rasterisation through the platform (Android PdfRenderer / iOS PDFKit,
// via the `printing` plugin), plus PDF import into notebooks.
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:printing/printing.dart';

import '../data/library.dart';
import '../data/local_store.dart';
import '../data/notebook.dart';
import '../ink/model.dart';
import 'pdf_parser.dart';

abstract class PdfEngine {
  /// Renders one page at [dpi]; null when the platform cannot rasterise.
  Future<ui.Image?> renderPage(Uint8List pdf, int pageIndex, double dpi);

  /// Page sizes in points, used when the parser could not read the file.
  Future<List<ui.Size>> pageSizes(Uint8List pdf);
}

class PrintingPdfEngine implements PdfEngine {
  @override
  Future<ui.Image?> renderPage(Uint8List pdf, int pageIndex, double dpi) async {
    try {
      final raster = await Printing.raster(pdf, pages: [pageIndex], dpi: dpi).first;
      return await raster.toImage();
    } catch (_) {
      return null;
    }
  }

  @override
  Future<List<ui.Size>> pageSizes(Uint8List pdf) async {
    const dpi = 9.0;
    final out = <ui.Size>[];
    try {
      await for (final r in Printing.raster(pdf, dpi: dpi)) {
        out.add(ui.Size(r.width * 72 / dpi, r.height * 72 / dpi));
      }
    } catch (_) {}
    return out;
  }
}

class ImportResult {
  const ImportResult(this.notebook, this.pageIds, this.textFound);
  final Notebook notebook;
  final List<String> pageIds;
  final bool textFound;
}

/// Imports [bytes] as page backgrounds. Creates a new notebook titled
/// [title], or inserts after [atIndex] in [into].
Future<ImportResult> importPdf({
  required Library library,
  required LocalStore store,
  required PdfEngine engine,
  required Uint8List bytes,
  required String title,
  Notebook? into,
  int? atIndex,
}) async {
  final assetId = await store.putAsset(bytes, 'application/pdf');
  var pages = await compute(PdfDocumentParser.parse, bytes);
  if (pages.isEmpty) {
    final sizes = await engine.pageSizes(bytes);
    pages = [for (final s in sizes) PdfPageInfo(s, '')];
  }
  if (pages.isEmpty) throw const FormatException('Unreadable PDF');
  final nb = into ?? Notebook(id: newId(), title: title, defaultTemplate: 'blank', sortIndex: -DateTime.now().millisecondsSinceEpoch.toDouble());
  final ids = <String>[];
  for (var i = 0; i < pages.length; i++) {
    final s = pages[i].size;
    final page = InkPage(
      id: newId(),
      notebookId: nb.id,
      paper: Paper(template: 'blank', size: PaperSize(_round(s.width), _round(s.height))),
      background: PageBackground(type: 'pdf', assetId: assetId, pageIndex: i),
    );
    await store.savePage(page, pdfText: pages[i].text);
    ids.add(page.id);
  }
  final at = (atIndex ?? nb.pageOrder.length).clamp(0, nb.pageOrder.length);
  nb.pageOrder.insertAll(at, ids);
  await store.saveNotebook(nb);
  return ImportResult(nb, ids, pages.any((p) => p.text.trim().isNotEmpty));
}

/// Adds an image as a page background (scaled to A4 width).
Future<String> importImagePage({
  required Library library,
  required LocalStore store,
  required Notebook into,
  required Uint8List bytes,
  required String mime,
  required ui.Size pixelSize,
  int? atIndex,
}) async {
  final assetId = await store.putAsset(bytes, mime);
  const w = 595.0;
  final h = _round(w * pixelSize.height / math.max(1, pixelSize.width));
  final page = await library.addPage(
    into,
    at: atIndex,
    template: 'blank',
    size: PaperSize(w, h),
    background: PageBackground(type: 'image', assetId: assetId),
  );
  return page.id;
}

double _round(double v) => (v * 100).roundToDouble() / 100;
