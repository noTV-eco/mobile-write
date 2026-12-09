// Offline-first storage: SQLite for metadata and sync state, one gzipped
// Ink v1 JSON blob per page, content-addressed asset files (sha256).
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

import '../ink/model.dart';
import 'notebook.dart';

class AssetInfo {
  const AssetInfo({required this.id, required this.mime, required this.size, this.uploaded = false, this.uploadOffset = 0, this.local = true});
  final String id, mime;
  final int size, uploadOffset;
  final bool uploaded, local;
}

/// Row state used by the sync engine.
class SyncRow {
  const SyncRow({required this.id, required this.rev, required this.dirty, required this.deleted, this.notebookId});
  final String id;
  final int rev;
  final bool dirty, deleted;
  final String? notebookId;
}

class LocalStore {
  LocalStore._(this.db, this.dir);

  final Database db;
  final Directory dir;
  final _changes = StreamController<String>.broadcast();
  final Map<String, InkPage> _pageCache = {};

  /// Emits `notebooks`, `pages:{notebookId}` or `assets` after local writes.
  Stream<String> get changes => _changes.stream;

  static const _schemaVersion = 1;

  static Future<LocalStore> open({DatabaseFactory? factory, required Directory dir, String? dbPath}) async {
    await dir.create(recursive: true);
    await Directory(p.join(dir.path, 'pages')).create(recursive: true);
    await Directory(p.join(dir.path, 'assets')).create(recursive: true);
    final f = factory ?? databaseFactory;
    final db = await f.openDatabase(
      dbPath ?? p.join(dir.path, 'write.db'),
      options: OpenDatabaseOptions(
        version: _schemaVersion,
        onCreate: (db, v) async {
          await db.execute('CREATE TABLE notebooks(id TEXT PRIMARY KEY, json TEXT NOT NULL, rev INTEGER NOT NULL DEFAULT 0, '
              'dirty INTEGER NOT NULL DEFAULT 0, deleted INTEGER NOT NULL DEFAULT 0, updated_at TEXT NOT NULL DEFAULT "")');
          await db.execute('CREATE TABLE pages(id TEXT PRIMARY KEY, notebook_id TEXT NOT NULL, rev INTEGER NOT NULL DEFAULT 0, '
              'dirty INTEGER NOT NULL DEFAULT 0, deleted INTEGER NOT NULL DEFAULT 0, updated_at TEXT NOT NULL DEFAULT "", '
              'width REAL NOT NULL DEFAULT 595, height REAL, content_height REAL NOT NULL DEFAULT 842, '
              'template TEXT NOT NULL DEFAULT "blank", background TEXT NOT NULL DEFAULT "none", '
              'recognized TEXT NOT NULL DEFAULT "", pdf_text TEXT NOT NULL DEFAULT "")');
          await db.execute('CREATE INDEX pages_nb ON pages(notebook_id)');
          await db.execute('CREATE TABLE assets(id TEXT PRIMARY KEY, mime TEXT NOT NULL, size INTEGER NOT NULL, '
              'uploaded INTEGER NOT NULL DEFAULT 0, upload_offset INTEGER NOT NULL DEFAULT 0, local INTEGER NOT NULL DEFAULT 1)');
          await db.execute('CREATE TABLE kv(key TEXT PRIMARY KEY, value TEXT NOT NULL)');
        },
      ),
    );
    return LocalStore._(db, dir);
  }

  Future<void> close() async {
    await _changes.close();
    await db.close();
  }

  void _emit(String what) {
    if (!_changes.isClosed) _changes.add(what);
  }

  // ---------------------------------------------------------------- kv
  Future<String?> getValue(String key) async {
    final r = await db.query('kv', where: 'key = ?', whereArgs: [key]);
    return r.isEmpty ? null : r.first['value'] as String;
  }

  Future<void> setValue(String key, String? value) async {
    if (value == null) {
      await db.delete('kv', where: 'key = ?', whereArgs: [key]);
    } else {
      await db.insert('kv', {'key': key, 'value': value}, conflictAlgorithm: ConflictAlgorithm.replace);
    }
  }

  // ---------------------------------------------------------- notebooks
  Future<List<Notebook>> notebooks({bool includeDeleted = false}) async {
    final rows = await db.query('notebooks', where: includeDeleted ? null : 'deleted = 0');
    return [for (final r in rows) Notebook.fromJson((jsonDecode(r['json'] as String) as Map).cast<String, dynamic>())];
  }

  Future<Notebook?> notebook(String id) async {
    final r = await db.query('notebooks', where: 'id = ? AND deleted = 0', whereArgs: [id]);
    if (r.isEmpty) return null;
    return Notebook.fromJson((jsonDecode(r.first['json'] as String) as Map).cast<String, dynamic>());
  }

  /// Local edit: marks dirty and bumps updatedAt (unless [fromServer]).
  Future<void> saveNotebook(Notebook nb, {bool fromServer = false}) async {
    if (!fromServer) nb.touch();
    if (fromServer) {
      // The server does not store favourites, trash, sort order or default paper.
      final r = await db.query('notebooks', columns: ['json'], where: 'id = ?', whereArgs: [nb.id]);
      if (r.isNotEmpty) {
        final local = Notebook.fromJson((jsonDecode(r.first['json'] as String) as Map).cast<String, dynamic>());
        nb = Notebook.withLocalFields(nb, local);
      }
    }
    await db.insert('notebooks', {
      'id': nb.id,
      'json': jsonEncode(nb.toJson()),
      'rev': nb.rev,
      'dirty': fromServer ? 0 : 1,
      'deleted': 0,
      'updated_at': nb.updatedAt,
    }, conflictAlgorithm: ConflictAlgorithm.replace);
    _emit('notebooks');
  }

  /// Permanently deletes a notebook and its pages (tombstoned for sync when
  /// the server knows them).
  Future<void> deleteNotebook(String id) async {
    final pages = await pageMetas(id);
    for (final pg in pages) {
      await deletePage(pg.id, emit: false);
    }
    final r = await db.query('notebooks', columns: ['rev'], where: 'id = ?', whereArgs: [id]);
    if (r.isEmpty) return;
    if ((r.first['rev'] as int) == 0) {
      await db.delete('notebooks', where: 'id = ?', whereArgs: [id]);
    } else {
      await db.update('notebooks', {'deleted': 1, 'dirty': 1}, where: 'id = ?', whereArgs: [id]);
    }
    _emit('notebooks');
  }

  // -------------------------------------------------------------- pages
  File _pageFile(String id) => File(p.join(dir.path, 'pages', '${_safe(id)}.json.gz'));

  static String _safe(String id) => id.replaceAll(RegExp(r'[^A-Za-z0-9_.-]'), '_');

  Future<List<PageMeta>> pageMetas(String notebookId) async {
    final rows = await db.query('pages', where: 'notebook_id = ? AND deleted = 0', whereArgs: [notebookId]);
    return [for (final r in rows) _meta(r)];
  }

  PageMeta _meta(Map<String, Object?> r) => PageMeta(
    id: r['id'] as String,
    notebookId: r['notebook_id'] as String,
    width: (r['width'] as num).toDouble(),
    height: (r['height'] as num?)?.toDouble(),
    contentHeight: (r['content_height'] as num).toDouble(),
    template: r['template'] as String,
    background: r['background'] as String,
    updatedAt: r['updated_at'] as String,
  );

  Future<PageMeta?> pageMeta(String id) async {
    final r = await db.query('pages', where: 'id = ? AND deleted = 0', whereArgs: [id]);
    return r.isEmpty ? null : _meta(r.first);
  }

  Future<InkPage?> loadPage(String id) async {
    final cached = _pageCache[id];
    if (cached != null) return cached;
    final f = _pageFile(id);
    if (!await f.exists()) return null;
    final page = InkPage.decode(await f.readAsBytes());
    _pageCache[id] = page;
    if (_pageCache.length > 24) _pageCache.remove(_pageCache.keys.first);
    return page;
  }

  /// Writes the blob atomically (tmp + rename) then the row.
  Future<void> savePage(InkPage page, {bool fromServer = false, String? pdfText}) async {
    if (!fromServer) page.touch();
    final f = _pageFile(page.id);
    final tmp = File('${f.path}.tmp');
    await tmp.writeAsBytes(page.encode(), flush: true);
    await tmp.rename(f.path);
    _pageCache[page.id] = page;
    final values = <String, Object?>{
      'id': page.id,
      'notebook_id': page.notebookId,
      'rev': page.rev,
      'dirty': fromServer ? 0 : 1,
      'deleted': 0,
      'updated_at': page.updatedAt,
      'width': page.paper.size.w,
      'height': page.paper.size.h,
      'content_height': page.heightFor(),
      'template': page.template,
      'background': page.background.type,
      'recognized': page.recognizedText,
    };
    final updated = await db.update('pages', values, where: 'id = ?', whereArgs: [page.id]);
    if (updated == 0) {
      await db.insert('pages', {...values, 'pdf_text': pdfText ?? ''});
    } else if (pdfText != null) {
      await db.update('pages', {'pdf_text': pdfText}, where: 'id = ?', whereArgs: [page.id]);
    }
    _emit('pages:${page.notebookId}');
  }

  Future<void> deletePage(String id, {bool emit = true}) async {
    final r = await db.query('pages', columns: ['rev', 'notebook_id'], where: 'id = ?', whereArgs: [id]);
    if (r.isEmpty) return;
    _pageCache.remove(id);
    final f = _pageFile(id);
    if (await f.exists()) await f.delete();
    if ((r.first['rev'] as int) == 0) {
      await db.delete('pages', where: 'id = ?', whereArgs: [id]);
    } else {
      await db.update('pages', {'deleted': 1, 'dirty': 1}, where: 'id = ?', whereArgs: [id]);
    }
    if (emit) _emit('pages:${r.first['notebook_id']}');
  }

  /// Removes a row entirely (after the server confirmed a tombstone).
  Future<void> purge(String table, String id) async {
    if (table == 'pages') {
      _pageCache.remove(id);
      final f = _pageFile(id);
      if (await f.exists()) await f.delete();
    }
    await db.delete(table, where: 'id = ?', whereArgs: [id]);
  }

  Future<List<SyncRow>> dirtyRows(String table) async {
    final rows = await db.query(table, where: 'dirty = 1');
    return [
      for (final r in rows)
        SyncRow(
          id: r['id'] as String,
          rev: r['rev'] as int,
          dirty: true,
          deleted: (r['deleted'] as int) == 1,
          notebookId: r['notebook_id'] as String?,
        ),
    ];
  }

  Future<SyncRow?> syncRow(String table, String id) async {
    final r = await db.query(table, where: 'id = ?', whereArgs: [id]);
    if (r.isEmpty) return null;
    return SyncRow(
      id: id,
      rev: r.first['rev'] as int,
      dirty: (r.first['dirty'] as int) == 1,
      deleted: (r.first['deleted'] as int) == 1,
      notebookId: r.first['notebook_id'] as String?,
    );
  }

  /// After a successful PUT: store the new rev and clear dirty, unless the
  /// row changed again meanwhile ([expectedUpdatedAt] differs).
  Future<void> markSynced(String table, String id, int rev, {String? expectedUpdatedAt}) async {
    final r = await db.query(table, columns: ['updated_at', if (table == 'notebooks') 'json'], where: 'id = ?', whereArgs: [id]);
    if (r.isEmpty) return;
    final stillSame = expectedUpdatedAt == null || r.first['updated_at'] == expectedUpdatedAt;
    final values = <String, Object?>{'rev': rev, if (stillSame) 'dirty': 0};
    if (table == 'notebooks') {
      final j = (jsonDecode(r.first['json'] as String) as Map).cast<String, dynamic>();
      j['rev'] = rev;
      values['json'] = jsonEncode(j);
    }
    await db.update(table, values, where: 'id = ?', whereArgs: [id]);
    if (table == 'pages') {
      // Keep the cached copy and the blob in step (the cache may be evicted).
      _pageCache[id]?.rev = rev;
      final f = _pageFile(id);
      if (await f.exists()) {
        final page = InkPage.decode(await f.readAsBytes())..rev = rev;
        await f.writeAsBytes(page.encode(), flush: true);
      }
    }
  }

  // ------------------------------------------------------------- assets
  File assetFile(String id) => File(p.join(dir.path, 'assets', _safe(id)));

  static String sha256Hex(List<int> bytes) => sha256.convert(bytes).toString();

  Future<String> putAsset(List<int> bytes, String mime) async {
    final id = sha256Hex(bytes);
    final f = assetFile(id);
    if (!await f.exists()) {
      final tmp = File('${f.path}.tmp');
      await tmp.writeAsBytes(bytes, flush: true);
      await tmp.rename(f.path);
    }
    await db.insert('assets', {'id': id, 'mime': mime, 'size': bytes.length, 'local': 1}, conflictAlgorithm: ConflictAlgorithm.ignore);
    await db.update('assets', {'local': 1}, where: 'id = ?', whereArgs: [id]);
    _emit('assets');
    return id;
  }

  /// Moves an existing file (e.g. a finished recording) into the store.
  Future<String> putAssetFile(File src, String mime) async {
    final digest = await sha256.bind(src.openRead()).first;
    final id = digest.toString();
    final f = assetFile(id);
    if (!await f.exists()) {
      try {
        await src.rename(f.path);
      } on FileSystemException {
        await src.copy(f.path);
        await src.delete();
      }
    } else {
      await src.delete();
    }
    final size = await f.length();
    await db.insert('assets', {'id': id, 'mime': mime, 'size': size, 'local': 1}, conflictAlgorithm: ConflictAlgorithm.ignore);
    _emit('assets');
    return id;
  }

  /// Records an asset known from the server but not downloaded yet.
  Future<void> rememberRemoteAsset(String id, String mime, int size) => db.insert(
    'assets',
    {'id': id, 'mime': mime, 'size': size, 'uploaded': 1, 'local': 0},
    conflictAlgorithm: ConflictAlgorithm.ignore,
  );

  Future<AssetInfo?> asset(String id) async {
    final r = await db.query('assets', where: 'id = ?', whereArgs: [id]);
    if (r.isEmpty) return null;
    final row = r.first;
    return AssetInfo(
      id: id,
      mime: row['mime'] as String,
      size: row['size'] as int,
      uploaded: (row['uploaded'] as int) == 1,
      uploadOffset: row['upload_offset'] as int,
      local: (row['local'] as int) == 1,
    );
  }

  Future<List<AssetInfo>> pendingUploads() async {
    final r = await db.query('assets', where: 'uploaded = 0 AND local = 1');
    return [
      for (final row in r)
        AssetInfo(id: row['id'] as String, mime: row['mime'] as String, size: row['size'] as int, uploadOffset: row['upload_offset'] as int),
    ];
  }

  Future<void> setUploadOffset(String id, int offset, {bool done = false}) =>
      db.update('assets', {'upload_offset': offset, if (done) 'uploaded': 1}, where: 'id = ?', whereArgs: [id]);

  Future<void> markAssetLocal(String id) => db.update('assets', {'local': 1}, where: 'id = ?', whereArgs: [id]);

  // ------------------------------------------------------------- search
  /// Notebook ids whose title, subject, tags, handwriting or PDF text match.
  Future<Map<String, String>> search(String query) async {
    final q = query.trim().toLowerCase();
    if (q.isEmpty) return {};
    final out = <String, String>{};
    for (final nb in await notebooks()) {
      final hay = '${nb.title} ${nb.subject} ${nb.tags.join(' ')}'.toLowerCase();
      if (hay.contains(q)) out[nb.id] = nb.title;
    }
    final like = '%${q.replaceAll('%', r'\%').replaceAll('_', r'\_')}%';
    final rows = await db.rawQuery(
      r"SELECT notebook_id, recognized, pdf_text FROM pages WHERE deleted = 0 AND (lower(recognized) LIKE ? ESCAPE '\' OR lower(pdf_text) LIKE ? ESCAPE '\')",
      [like, like],
    );
    for (final r in rows) {
      final id = r['notebook_id'] as String;
      if (out.containsKey(id)) continue;
      final text = '${r['recognized']} ${r['pdf_text']}';
      final i = text.toLowerCase().indexOf(q);
      final start = (i - 30).clamp(0, text.length), end = (i + q.length + 30).clamp(0, text.length);
      out[id] = (start > 0 ? '…' : '') + text.substring(start, end).replaceAll('\n', ' ') + (end < text.length ? '…' : '');
    }
    return out;
  }

  /// Bytes used by page blobs and assets.
  Future<(int pages, int assets)> storageUsage() async {
    Future<int> sizeOf(String sub) async {
      var total = 0;
      final d = Directory(p.join(dir.path, sub));
      if (!await d.exists()) return 0;
      await for (final e in d.list()) {
        if (e is File) total += await e.length();
      }
      return total;
    }

    return (await sizeOf('pages'), await sizeOf('assets'));
  }

  /// Deletes local copies of assets that no page references and that the
  /// server already has (they can be downloaded again).
  Future<int> pruneAssets(Set<String> referenced) async {
    final rows = await db.query('assets', where: 'uploaded = 1 AND local = 1');
    var freed = 0;
    for (final r in rows) {
      final id = r['id'] as String;
      if (referenced.contains(id)) continue;
      final f = assetFile(id);
      if (await f.exists()) {
        freed += await f.length();
        await f.delete();
      }
      await db.update('assets', {'local': 0}, where: 'id = ?', whereArgs: [id]);
    }
    return freed;
  }
}
