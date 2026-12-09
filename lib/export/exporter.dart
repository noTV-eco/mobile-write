// Export: PDF with vector ink (strokes become filled outline paths, the
// highlighter keeps its multiply blend), PNG per page, and ZIP (Ink v1 JSON +
// PNGs + assets) for backup. PDF backgrounds are re-embedded as 200 dpi
// rasters under the vector ink; text objects stay real text.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:archive/archive.dart';
import 'package:flutter/foundation.dart' show Listenable, VoidCallback;
import 'package:path_provider/path_provider.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import 'package:share_plus/share_plus.dart';

import '../data/local_store.dart';
import '../data/notebook.dart';
import '../ink/model.dart';
import '../ink/render.dart';
import '../ink/stroke_geometry.dart';
import '../ink/templates.dart' show isDarkPaper;
import '../pdf/pdf_engine.dart';

/// Preloads every image an export needs so rendering can be synchronous.
class PreloadedImages implements ImageSource {
  PreloadedImages._();
  final Map<String, ui.Image> _images = {};
  final Map<String, ui.Image> _backgrounds = {};
  final _n = _Silent();

  static Future<PreloadedImages> load(List<InkPage> pages, LocalStore store, PdfEngine pdf, {double backgroundDpi = 200}) async {
    final out = PreloadedImages._();
    final pdfBytes = <String, Uint8List>{};
    for (final page in pages) {
      final bg = page.background;
      if (bg.assetId != null && bg.type != 'none') {
        final key = '${bg.assetId}:${bg.pageIndex ?? 0}';
        if (!out._backgrounds.containsKey(key)) {
          final f = store.assetFile(bg.assetId!);
          if (await f.exists()) {
            if (bg.type == 'pdf') {
              final bytes = pdfBytes[bg.assetId!] ??= await f.readAsBytes();
              final img = await pdf.renderPage(bytes, bg.pageIndex ?? 0, backgroundDpi);
              if (img != null) out._backgrounds[key] = img;
            } else {
              final img = await _decode(await f.readAsBytes());
              if (img != null) out._backgrounds[key] = img;
            }
          }
        }
      }
      for (final o in page.objects) {
        final id = o.assetId;
        if (o.type == 'image' && id != null && !out._images.containsKey(id)) {
          final f = store.assetFile(id);
          if (await f.exists()) {
            final img = await _decode(await f.readAsBytes());
            if (img != null) out._images[id] = img;
          }
        }
      }
    }
    return out;
  }

  static Future<ui.Image?> _decode(Uint8List bytes) async {
    try {
      final codec = await ui.instantiateImageCodec(bytes);
      return (await codec.getNextFrame()).image;
    } catch (_) {
      return null;
    }
  }

  @override
  ui.Image? image(String assetId) => _images[assetId];

  @override
  ui.Image? background(PageBackground bg, double pxPerUnit) => _backgrounds['${bg.assetId}:${bg.pageIndex ?? 0}'];

  @override
  Listenable get onChanged => _n;

  void dispose() {
    for (final i in [..._images.values, ..._backgrounds.values]) {
      i.dispose();
    }
  }
}

class _Silent implements Listenable {
  @override
  void addListener(VoidCallback listener) {}
  @override
  void removeListener(VoidCallback listener) {}
}

Future<Uint8List> _png(ui.Image img) async => (await img.toByteData(format: ui.ImageByteFormat.png))!.buffer.asUint8List();

/// Renders a page (paper, background, ink, objects) to PNG at [scale] px/unit.
Future<Uint8List> renderPagePng(InkPage page, ImageSource images, {double scale = 2}) async {
  final scene = PageScene(page);
  final w = page.paper.size.w, h = scene.height;
  final rec = ui.PictureRecorder();
  final canvas = ui.Canvas(rec);
  canvas.scale(scale);
  scene.paintRegion(canvas, ui.Rect.fromLTWH(0, 0, w, h), images, pxPerUnit: scale);
  final pic = rec.endRecording();
  final img = await pic.toImage((w * scale).round(), (h * scale).round());
  pic.dispose();
  final bytes = await _png(img);
  img.dispose();
  return bytes;
}

PdfColor _pdfColor(String hex) {
  final c = parseHexColor(hex);
  return PdfColor(c.r, c.g, c.b);
}

/// Paper template as vector lines (rendered via a tiny recording canvas and
/// replayed as PDF lines would be complex; templates are simple, so the PDF
/// gets a light raster of the template only when it is not blank).
Future<Uint8List?> _templatePng(InkPage page, double height) async {
  if (page.paper.template == 'blank') return null;
  final p = InkPage(id: 't', notebookId: 't', paper: page.paper.copy());
  final rec = ui.PictureRecorder();
  final canvas = ui.Canvas(rec);
  const s = 2.0;
  canvas.scale(s);
  PageScene(p)
    ..height = height
    ..paintRegion(canvas, ui.Rect.fromLTWH(0, 0, page.paper.size.w, height), NoImages(), includeStrokes: false);
  final pic = rec.endRecording();
  final img = await pic.toImage((page.paper.size.w * s).round(), (height * s).round());
  pic.dispose();
  final bytes = await _png(img);
  img.dispose();
  return bytes;
}

Future<Uint8List> _objectPng(InkObject o, ImageSource images) async {
  const s = 4.0;
  final b = o.bounds;
  final rec = ui.PictureRecorder();
  final canvas = ui.Canvas(rec);
  canvas.scale(s);
  canvas.translate(-b.left, -b.top);
  paintObject(canvas, o, images);
  final pic = rec.endRecording();
  final img = await pic.toImage(math.max(1, (b.width * s).ceil()), math.max(1, (b.height * s).ceil()));
  pic.dispose();
  final bytes = await _png(img);
  img.dispose();
  return bytes;
}

Future<Uint8List> exportPdf(Notebook nb, List<InkPage> pages, ImageSource images) async {
  final doc = pw.Document(title: nb.title, creator: 'noemt Write');
  for (final page in pages) {
    final scene = PageScene(page);
    final w = page.paper.size.w, h = scene.height;
    final bgImg = page.background.type == 'none' ? null : images.background(page.background, 3);
    final bgPng = bgImg == null ? null : await _png(bgImg);
    final templatePng = await _templatePng(page, h);
    final objectPngs = <String, Uint8List>{
      for (final o in page.objects)
        if (o.type != 'text' && !(o.type == 'tape' && !o.hidden)) o.id: await _objectPng(o, images),
    };
    final strokes = [
      for (final s in page.strokes) (s, outlinePolygon(strokeSamples(s)), ToolProfile.of(s.tool)),
    ];
    doc.addPage(pw.Page(
      pageFormat: PdfPageFormat(w, h, marginAll: 0),
      build: (ctx) => pw.Stack(children: [
        pw.Positioned.fill(child: pw.Container(color: _pdfColor(page.paper.color))),
        if (bgPng != null) pw.Positioned.fill(child: pw.Image(pw.MemoryImage(bgPng), fit: pw.BoxFit.fill)),
        if (templatePng != null && bgPng == null) pw.Positioned.fill(child: pw.Image(pw.MemoryImage(templatePng), fit: pw.BoxFit.fill)),
        pw.Positioned.fill(
          child: pw.CustomPaint(
            size: PdfPoint(w, h),
            painter: (g, size) {
              for (final (s, poly, prof) in strokes) {
                if (poly.length < 3) continue;
                g.saveContext();
                g.setGraphicState(PdfGraphicState(
                  opacity: prof.paintAlpha(s),
                  blendMode: prof.blend == ui.BlendMode.multiply ? PdfBlendMode.multiply : PdfBlendMode.normal,
                ));
                g.setFillColor(_pdfColor(s.color));
                g.moveTo(poly.first.dx, h - poly.first.dy);
                for (final p in poly.skip(1)) {
                  g.lineTo(p.dx, h - p.dy);
                }
                g.closePath();
                g.fillPath();
                g.restoreContext();
              }
            },
          ),
        ),
        for (final o in page.objects)
          if (o.type == 'text')
            pw.Positioned(
              left: o.x,
              top: o.y,
              child: pw.Transform.rotate(
                angle: -o.rot,
                child: pw.SizedBox(
                  width: o.w,
                  child: pw.Text(o.text, style: pw.TextStyle(fontSize: o.fontSize, color: _pdfColor(o.textColor), lineSpacing: o.fontSize * 0.25)),
                ),
              ),
            )
          else if (objectPngs[o.id] != null)
            pw.Positioned(
              left: o.bounds.left,
              top: o.bounds.top,
              child: pw.Image(pw.MemoryImage(objectPngs[o.id]!), width: o.bounds.width, height: o.bounds.height),
            ),
      ]),
    ));
  }
  return doc.save();
}

Future<Uint8List> exportZip(Notebook nb, List<InkPage> pages, LocalStore store, ImageSource images) async {
  final archive = Archive();
  void add(String name, List<int> bytes) => archive.addFile(ArchiveFile(name, bytes.length, bytes));
  add('notebook.json', utf8.encode(const JsonEncoder.withIndent('  ').convert(nb.toJson())));
  final assets = <String>{};
  for (var i = 0; i < pages.length; i++) {
    final p = pages[i];
    final n = (i + 1).toString().padLeft(3, '0');
    add('pages/$n-${p.id}.json', utf8.encode(jsonEncode(p.toJson())));
    add('pages/$n.png', await renderPagePng(p, images));
    if (p.background.assetId != null) assets.add(p.background.assetId!);
    for (final o in p.objects) {
      if (o.assetId != null) assets.add(o.assetId!);
    }
    for (final a in p.audioMarks) {
      assets.add(a.assetId);
    }
  }
  for (final id in assets) {
    final f = store.assetFile(id);
    if (await f.exists()) add('assets/$id', await f.readAsBytes());
  }
  add('README.txt', utf8.encode('noemt Write export. pages/*.json use Ink format version 1; assets are named by sha256.\n'));
  return Uint8List.fromList(ZipEncoder().encode(archive));
}

String safeFileName(String title) {
  final t = title.trim().replaceAll(RegExp(r'[^\w\- äöüÄÖÜß]'), '_');
  return t.isEmpty ? 'notes' : (t.length > 60 ? t.substring(0, 60) : t);
}

Future<File> writeExportFile(String name, List<int> bytes) async {
  final dir = await getTemporaryDirectory();
  final f = File('${dir.path}/$name');
  await f.writeAsBytes(bytes, flush: true);
  return f;
}

Future<void> shareFiles(List<File> files, {String? subject}) async {
  await SharePlus.instance.share(ShareParams(files: [for (final f in files) XFile(f.path)], subject: subject));
}

Future<bool> printPdf(String name, Uint8List pdf) => Printing.layoutPdf(onLayout: (_) async => pdf, name: name);

/// True when a page needs a light text colour for contrast.
bool pageIsDark(InkPage p) => isDarkPaper(p.paper.color);
