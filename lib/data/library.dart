// Notebook and page operations on top of [LocalStore].
import 'dart:convert';
import 'dart:math' as math;

import '../ink/geometry.dart';
import '../ink/model.dart';
import 'local_store.dart';
import 'notebook.dart';

/// Solid book-cloth colours for covers: navy, forest, teal, mustard, tomato,
/// rose, lavender, slate, graphite.
const coverColors = ['#24427A', '#2F6B57', '#2D7F8C', '#D4A52A', '#D0663B', '#C2577A', '#7D6BB0', '#5F6B78', '#2C2E33'];

class Library {
  Library(this.store);
  final LocalStore store;

  Future<List<String>> subjects() async {
    final raw = await store.getValue('subjects');
    final saved = raw == null ? <String>[] : [for (final s in jsonDecode(raw) as List) s as String];
    for (final nb in await store.notebooks()) {
      if (nb.subject.isNotEmpty && !saved.contains(nb.subject)) saved.add(nb.subject);
    }
    return saved;
  }

  Future<void> saveSubjects(List<String> subjects) => store.setValue('subjects', jsonEncode(subjects));

  Future<void> addSubject(String name) async {
    final s = await subjects();
    if (name.trim().isEmpty || s.contains(name.trim())) return;
    await saveSubjects([...s, name.trim()]);
  }

  Future<void> renameSubject(String from, String to) async {
    final s = await subjects();
    await saveSubjects([for (final x in s) x == from ? to : x]);
    for (final nb in await store.notebooks()) {
      if (nb.subject == from) {
        nb.subject = to;
        await store.saveNotebook(nb);
      }
    }
  }

  Future<void> deleteSubject(String name) async {
    final s = await subjects();
    await saveSubjects([for (final x in s) if (x != name) x]);
    for (final nb in await store.notebooks()) {
      if (nb.subject == name) {
        nb.subject = '';
        await store.saveNotebook(nb);
      }
    }
  }

  Future<Notebook> createNotebook({
    required String title,
    String subject = '',
    String? cover,
    String template = 'lined',
    PaperSize size = PaperSize.a4,
    String paperColor = '#FFFFFF',
  }) async {
    final nb = Notebook(
      id: newId(),
      title: title,
      subject: subject,
      cover: cover ?? coverColors[math.Random().nextInt(coverColors.length)],
      defaultTemplate: template,
      defaultSize: size,
      sortIndex: -DateTime.now().millisecondsSinceEpoch.toDouble(),
    );
    final page = InkPage(id: newId(), notebookId: nb.id, paper: Paper(template: template, size: size, color: paperColor));
    nb.pageOrder = [page.id];
    await store.savePage(page);
    await store.saveNotebook(nb);
    return nb;
  }

  Future<void> rename(Notebook nb, String title) async {
    nb.title = title;
    await store.saveNotebook(nb);
  }

  Future<void> trash(Notebook nb) async {
    nb.trashedAt = DateTime.now().toUtc().toIso8601String();
    await store.saveNotebook(nb);
  }

  Future<void> restore(Notebook nb) async {
    nb.trashedAt = null;
    await store.saveNotebook(nb);
  }

  Future<void> emptyTrash() async {
    for (final nb in await store.notebooks()) {
      if (nb.trashed) await store.deleteNotebook(nb.id);
    }
  }

  /// Notebooks trashed more than [days] ago are deleted for good.
  Future<int> purgeOldTrash({int days = 30}) async {
    final cutoff = DateTime.now().toUtc().subtract(Duration(days: days));
    var n = 0;
    for (final nb in await store.notebooks()) {
      final t = nb.trashedAt == null ? null : DateTime.tryParse(nb.trashedAt!);
      if (t != null && t.isBefore(cutoff)) {
        await store.deleteNotebook(nb.id);
        n++;
      }
    }
    return n;
  }

  Future<Notebook> duplicateNotebook(Notebook src, {required String titleSuffix}) async {
    final nb = Notebook.fromJson({
      ...src.toJson(),
      'id': newId(),
      'title': '${src.title} $titleSuffix'.trim(),
      'rev': 0,
      'pageOrder': <String>[],
      'createdAt': DateTime.now().toUtc().toIso8601String(),
    });
    nb.trashedAt = null;
    for (final pid in src.pageOrder) {
      final page = await store.loadPage(pid);
      if (page == null) continue;
      final copy = page.deepCopy(id: newId(), notebookId: nb.id);
      await store.savePage(copy);
      nb.pageOrder.add(copy.id);
    }
    await store.saveNotebook(nb);
    return nb;
  }

  /// Reorders notebooks by assigning increasing sort indices.
  Future<void> reorder(List<Notebook> ordered) async {
    for (var i = 0; i < ordered.length; i++) {
      if (ordered[i].sortIndex != i.toDouble()) {
        ordered[i].sortIndex = i.toDouble();
        await store.saveNotebook(ordered[i]);
      }
    }
  }

  Future<InkPage> addPage(Notebook nb, {int? at, String? template, PaperSize? size, String? color, PageBackground? background}) async {
    final ref = nb.pageOrder.isEmpty ? null : await store.loadPage(nb.pageOrder[(at ?? nb.pageOrder.length) - 1 < 0 ? 0 : math.min(nb.pageOrder.length - 1, (at ?? nb.pageOrder.length) - 1)]);
    final page = InkPage(
      id: newId(),
      notebookId: nb.id,
      paper: Paper(
        template: template ?? ref?.template ?? nb.defaultTemplate ?? 'lined',
        size: size ?? (ref?.background.type == 'none' ? ref?.paper.size : null) ?? nb.defaultSize ?? PaperSize.a4,
        color: color ?? ref?.paper.color ?? '#FFFFFF',
      ),
      background: background ?? PageBackground.none,
    );
    await store.savePage(page);
    nb.pageOrder.insert((at ?? nb.pageOrder.length).clamp(0, nb.pageOrder.length), page.id);
    await store.saveNotebook(nb);
    return page;
  }

  Future<InkPage?> duplicatePage(Notebook nb, String pageId) async {
    final page = await store.loadPage(pageId);
    if (page == null) return null;
    final copy = page.deepCopy(id: newId());
    await store.savePage(copy);
    nb.pageOrder.insert(nb.pageOrder.indexOf(pageId) + 1, copy.id);
    await store.saveNotebook(nb);
    return copy;
  }

  Future<void> deletePage(Notebook nb, String pageId) async {
    nb.pageOrder.remove(pageId);
    await store.deletePage(pageId);
    if (nb.pageOrder.isEmpty) {
      await addPage(nb);
    } else {
      await store.saveNotebook(nb);
    }
  }

  Future<void> reorderPages(Notebook nb, List<String> order) async {
    nb.pageOrder = List.of(order);
    await store.saveNotebook(nb);
  }

  Future<void> movePageTo(Notebook from, String pageId, Notebook to) async {
    final page = await store.loadPage(pageId);
    if (page == null || from.id == to.id) return;
    page.notebookId = to.id;
    await store.savePage(page);
    from.pageOrder.remove(pageId);
    to.pageOrder.add(pageId);
    await store.saveNotebook(to);
    if (from.pageOrder.isEmpty) {
      await addPage(from);
    } else {
      await store.saveNotebook(from);
    }
  }

  /// Rotates a page 90 degrees clockwise: paper swaps orientation, content
  /// turns with it. Pages with a PDF/image background keep their size and
  /// only content rotates around the centre.
  Future<void> rotatePage(String pageId) async {
    final page = await store.loadPage(pageId);
    if (page == null || page.paper.size.infinite) return;
    final w = page.paper.size.w, h = page.paper.size.h!;
    // Rotate about origin by +90deg then shift so content stays on the page: (x,y) -> (h - y, x).
    final m = const Affine(0, 1, -1, 0, 0, 0).multiply(Affine.identity);
    final shift = Affine.translate(h, 0).multiply(m);
    final strokes = [for (final s in page.strokes) transformStroke(s, shift)];
    final objects = [for (final o in page.objects) transformObject(o, shift)];
    page.strokes
      ..clear()
      ..addAll(strokes);
    page.objects
      ..clear()
      ..addAll(objects);
    if (page.background.type == 'none') {
      page.paper.size = PaperSize(h, w);
    } else {
      // Background keeps its geometry; bring content back onto the page.
      final back = Affine.translate((w - h) / 2, (h - w) / 2);
      final s2 = [for (final s in page.strokes) transformStroke(s, back)];
      final o2 = [for (final o in page.objects) transformObject(o, back)];
      page.strokes
        ..clear()
        ..addAll(s2);
      page.objects
        ..clear()
        ..addAll(o2);
    }
    await store.savePage(page);
  }

  Future<Set<String>> referencedAssets() async {
    final out = <String>{};
    for (final nb in await store.notebooks()) {
      if (nb.cover?.startsWith('asset:') == true) out.add(nb.cover!.substring(6));
      for (final pid in nb.pageOrder) {
        final page = await store.loadPage(pid);
        if (page == null) continue;
        if (page.background.assetId != null) out.add(page.background.assetId!);
        for (final o in page.objects) {
          if (o.assetId != null) out.add(o.assetId!);
        }
        for (final a in page.audioMarks) {
          out.add(a.assetId);
        }
      }
    }
    return out;
  }
}
