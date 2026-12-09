// Offline-first delta sync against the notes API. Pull (changes feed with a
// cursor, tombstones included), then push (assets first, resumable; then
// notebooks and pages with If-Match revs; 409 -> merge and retry). Runs on
// demand, after local edits (debounced), on server events (SSE), every few
// minutes and when the app resumes; failures back off exponentially.
import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../data/local_store.dart';
import '../data/notebook.dart';
import '../ink/model.dart';
import 'merge.dart';
import 'notes_api.dart';

enum SyncStatus { disabled, signedOut, idle, syncing, offline, error }

class SyncEngine extends ChangeNotifier with WidgetsBindingObserver {
  SyncEngine({
    required this.store,
    required NotesApi Function() api,
    this.periodic = const Duration(minutes: 5),
    this.debounce = const Duration(seconds: 3),
    this.newId = _defaultId,
    this.random,
  }) : _apiFactory = api;

  final LocalStore store;
  final NotesApi Function() _apiFactory;
  final Duration periodic, debounce;
  final String Function() newId;
  final math.Random? random;

  static String _defaultId() => newIdForSync();

  SyncStatus status = SyncStatus.signedOut;
  DateTime? lastSync;
  String? lastError;
  int failures = 0;
  int conflictCopies = 0;

  /// Assets the server refused for good (hash, type or quota); kept locally.
  final Set<String> rejectedAssets = {};
  bool enabled = false;
  bool _running = false, _again = false;
  Timer? _debounceTimer, _periodicTimer, _retryTimer;
  StreamSubscription<String>? _localSub, _sseSub;
  int _sseFailures = 0;
  Timer? _sseRetry;
  bool _foreground = true;
  bool _observing = false;

  /// Called with page ids whose content was replaced from the server.
  void Function(Set<String> pageIds, Set<String> notebookIds)? onRemoteChanges;

  /// Called when the server rejects our credentials.
  VoidCallback? onUnauthorized;

  NotesApi get _api => _apiFactory();

  /// Starts automatic sync (signed in and auto-sync on).
  void start({bool auto = true}) {
    enabled = true;
    status = SyncStatus.idle;
    _periodicTimer?.cancel();
    if (auto) {
      // Manual mode (tests, "sync now" without auto-sync) only syncs on demand.
      _localSub ??= store.changes.listen((_) {
        if (!_running) schedule();
      });
      _periodicTimer = Timer.periodic(periodic, (_) => syncNow());
      if (!_observing) {
        _observing = true;
        WidgetsBinding.instance.addObserver(this);
      }
      _connectSse();
    }
    notifyListeners();
    syncNow();
  }

  void stop({SyncStatus to = SyncStatus.signedOut}) {
    enabled = false;
    status = to;
    _debounceTimer?.cancel();
    _periodicTimer?.cancel();
    _retryTimer?.cancel();
    _sseRetry?.cancel();
    _sseSub?.cancel();
    _sseSub = null;
    _localSub?.cancel();
    _localSub = null;
    if (_observing) {
      _observing = false;
      WidgetsBinding.instance.removeObserver(this);
    }
    notifyListeners();
  }

  void schedule() {
    if (!enabled) return;
    _debounceTimer?.cancel();
    _debounceTimer = Timer(debounce, syncNow);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final fg = state == AppLifecycleState.resumed;
    if (fg == _foreground) return;
    _foreground = fg;
    if (!enabled) return;
    if (fg) {
      syncNow();
      _connectSse();
    } else {
      _sseSub?.cancel();
      _sseSub = null;
      // Push pending edits before the OS suspends us.
      syncNow();
    }
  }

  void _connectSse() {
    if (!enabled || !_foreground || _sseSub != null) return;
    try {
      _sseSub = _api.events().listen(
        (_) {
          _sseFailures = 0;
          schedule();
        },
        onError: (Object e) => _sseLost(e),
        onDone: () => _sseLost(null),
        cancelOnError: true,
      );
    } catch (e) {
      _sseLost(e);
    }
  }

  void _sseLost(Object? e) {
    _sseSub = null;
    if (e is UnauthorizedException) {
      _unauthorized();
      return;
    }
    if (!enabled || !_foreground) return;
    _sseFailures++;
    _sseRetry?.cancel();
    _sseRetry = Timer(backoffDelay(_sseFailures), _connectSse);
  }

  /// 2 s, 4 s, 8 s ... capped at 5 min, with +-20 % jitter.
  Duration backoffDelay(int n) {
    final base = math.min(300.0, 2 * math.pow(2, math.max(0, n - 1)).toDouble());
    final jitter = random == null ? 1.0 : 0.8 + random!.nextDouble() * 0.4;
    return Duration(milliseconds: (base * 1000 * jitter).round());
  }

  void _unauthorized() {
    stop(to: SyncStatus.signedOut);
    lastError = 'unauthorized';
    onUnauthorized?.call();
    notifyListeners();
  }

  Future<int> pendingCount() async {
    final n = await store.dirtyRows('notebooks'), p = await store.dirtyRows('pages'), a = await store.pendingUploads();
    return n.length + p.length + a.length;
  }

  /// Runs one sync pass (coalesces concurrent calls).
  Future<void> syncNow() async {
    if (!enabled) return;
    if (_running) {
      _again = true;
      return;
    }
    _running = true;
    _retryTimer?.cancel();
    status = SyncStatus.syncing;
    notifyListeners();
    try {
      do {
        _again = false;
        final changedPages = <String>{}, changedNotebooks = <String>{};
        await _pull(changedPages, changedNotebooks);
        final conflicts = await _push(changedPages, changedNotebooks);
        if (conflicts) await _pull(changedPages, changedNotebooks);
        if (changedPages.isNotEmpty || changedNotebooks.isNotEmpty) onRemoteChanges?.call(changedPages, changedNotebooks);
      } while (_again && enabled);
      failures = 0;
      lastSync = DateTime.now();
      lastError = null;
      status = SyncStatus.idle;
    } on UnauthorizedException {
      _running = false;
      _unauthorized();
      return;
    } catch (e) {
      failures++;
      lastError = e is ApiException ? 'http ${e.status}' : 'network';
      status = e is ApiException ? SyncStatus.error : SyncStatus.offline;
      if (enabled) _retryTimer = Timer(backoffDelay(failures), syncNow);
    } finally {
      _running = false;
    }
    notifyListeners();
  }

  // ------------------------------------------------------------------ pull
  Future<void> _pull(Set<String> changedPages, Set<String> changedNotebooks) async {
    var cursor = await store.getValue('sync.cursor');
    var guard = 0;
    while (guard++ < 1000) {
      ChangesResult res;
      try {
        res = await _api.changes(cursor);
      } on ApiException catch (e) {
        // Unknown cursor (server reset): start over with a full listing.
        if (e.status != 400 || cursor == null) rethrow;
        cursor = null;
        await store.setValue('sync.cursor', null);
        continue;
      }
      // Notebooks first so pages land in known notebooks.
      final items = [...res.items.where((i) => i.kind == 'notebook'), ...res.items.where((i) => i.kind == 'page'), ...res.items.where((i) => i.kind == 'asset')];
      for (final item in items) {
        switch (item.kind) {
          case 'notebook':
            await _pullNotebook(item, changedNotebooks);
          case 'page':
            await _pullPage(item, changedPages, changedNotebooks);
          case 'asset':
            if (!item.deleted && await store.asset(item.id) == null) await store.rememberRemoteAsset(item.id, 'application/octet-stream', 0);
        }
      }
      if (res.cursor.isNotEmpty) {
        cursor = res.cursor;
        await store.setValue('sync.cursor', cursor);
      }
      if (!res.more) break;
    }
  }

  Future<void> _pullNotebook(ChangeItem item, Set<String> changed) async {
    final local = await store.syncRow('notebooks', item.id);
    if (item.deleted) {
      if (local == null) return;
      if (local.dirty && !local.deleted) {
        await _forkNotebook(item.id);
      } else {
        for (final m in await store.pageMetas(item.id)) {
          await store.purge('pages', m.id);
        }
        await store.purge('notebooks', item.id);
      }
      changed.add(item.id);
      return;
    }
    if (local != null && item.rev <= local.rev) return;
    final j = await _api.get('notebooks', item.id);
    if (j == null) return;
    final server = Notebook.fromJson(j);
    if (local == null || !local.dirty) {
      await store.saveNotebook(server, fromServer: true);
    } else if (local.deleted) {
      // We deleted it, they edited it: their edit wins, bring it back.
      await store.saveNotebook(server, fromServer: true);
    } else {
      final mine = await store.notebook(item.id);
      if (mine == null) return;
      final merged = mergeNotebook(mine, server);
      await _saveNotebookDirty(merged);
    }
    changed.add(item.id);
  }

  /// The merge is a new local edit: saved dirty with the server rev.
  Future<void> _saveNotebookDirty(Notebook nb) => store.saveNotebook(nb);

  Future<void> _pullPage(ChangeItem item, Set<String> changedPages, Set<String> changedNotebooks) async {
    final local = await store.syncRow('pages', item.id);
    if (item.deleted) {
      if (local == null) return;
      if (local.dirty && !local.deleted) {
        // Edited here, deleted there: keep our content as a new page.
        final page = await store.loadPage(item.id);
        if (page != null) {
          final copy = page.deepCopy(id: newId());
          await store.savePage(copy);
          await _replaceInOrder(page.notebookId, item.id, copy.id);
          changedNotebooks.add(page.notebookId);
        }
      }
      final nbId = local.notebookId;
      await store.purge('pages', item.id);
      if (nbId != null) await _removeFromOrder(nbId, item.id);
      changedPages.add(item.id);
      return;
    }
    if (local != null && item.rev <= local.rev) return;
    final j = await _api.get('pages', item.id);
    if (j == null) return;
    final server = InkPage.fromJson(j);
    if (local == null || !local.dirty || local.deleted) {
      await store.savePage(server, fromServer: true);
      if (local == null || local.deleted) await _ensureInOrder(server.notebookId, server.id);
    } else {
      final mine = await store.loadPage(item.id);
      if (mine == null) {
        await store.savePage(server, fromServer: true);
      } else {
        await _applyResolution(resolvePage(mine, server, newId), changedNotebooks);
      }
    }
    changedPages.add(item.id);
  }

  Future<void> _applyResolution(PageResolution r, Set<String> changedNotebooks) async {
    final w = r.winner!;
    if (r.localWon) {
      await store.savePage(w);
    } else {
      await store.savePage(w, fromServer: true);
    }
    final copy = r.conflictCopy;
    if (copy != null) {
      conflictCopies++;
      await store.savePage(copy);
      await _insertAfter(copy.notebookId, w.id, copy.id);
      changedNotebooks.add(copy.notebookId);
    }
  }

  Future<void> _forkNotebook(String id) async {
    final nb = await store.notebook(id);
    if (nb == null) return;
    final fork = Notebook.fromJson({...nb.toWireJson(), 'id': newId(), 'rev': 0, 'pageOrder': <String>[]});
    for (final pid in nb.pageOrder) {
      final p = await store.loadPage(pid);
      if (p == null) continue;
      final copy = p.deepCopy(id: newId(), notebookId: fork.id);
      await store.savePage(copy);
      fork.pageOrder.add(copy.id);
      await store.purge('pages', pid);
    }
    await store.saveNotebook(fork);
    await store.purge('notebooks', id);
  }

  Future<void> _ensureInOrder(String nbId, String pageId) async {
    final nb = await store.notebook(nbId);
    if (nb == null || nb.pageOrder.contains(pageId)) return;
    nb.pageOrder.add(pageId);
    await store.saveNotebook(nb);
  }

  Future<void> _insertAfter(String nbId, String after, String pageId) async {
    final nb = await store.notebook(nbId);
    if (nb == null || nb.pageOrder.contains(pageId)) return;
    final i = nb.pageOrder.indexOf(after);
    nb.pageOrder.insert(i < 0 ? nb.pageOrder.length : i + 1, pageId);
    await store.saveNotebook(nb);
  }

  Future<void> _replaceInOrder(String nbId, String from, String to) async {
    final nb = await store.notebook(nbId);
    if (nb == null) return;
    final i = nb.pageOrder.indexOf(from);
    if (i < 0) {
      nb.pageOrder.add(to);
    } else {
      nb.pageOrder[i] = to;
    }
    await store.saveNotebook(nb);
  }

  Future<void> _removeFromOrder(String nbId, String pageId) async {
    final nb = await store.notebook(nbId);
    if (nb == null || !nb.pageOrder.contains(pageId)) return;
    final row = await store.syncRow('notebooks', nbId);
    nb.pageOrder.remove(pageId);
    if (row != null && !row.dirty) {
      await store.saveNotebook(nb, fromServer: true);
    } else {
      await store.saveNotebook(nb);
    }
  }

  // ------------------------------------------------------------------ push
  /// Returns true when a conflict was resolved (another pull is useful).
  Future<bool> _push(Set<String> changedPages, Set<String> changedNotebooks) async {
    var conflicts = false;
    final api = _api;
    for (final a in await store.pendingUploads()) {
      final f = store.assetFile(a.id);
      if (!await f.exists()) continue;
      final bytes = await f.readAsBytes();
      try {
        // The server's Upload-Offset is authoritative; the local offset is only a hint.
        final (offset, complete) = await api.headAsset(a.id, bytes.length);
        if (!complete) {
          await api.uploadAsset(a.id, bytes, a.mime, start: offset, onProgress: (o) => store.setUploadOffset(a.id, o));
        }
        await store.setUploadOffset(a.id, bytes.length, done: true);
        rejectedAssets.remove(a.id);
      } on AssetRejected {
        // Kept locally; never blocks the rest of the sync.
        rejectedAssets.add(a.id);
      }
    }
    for (final row in await store.dirtyRows('notebooks')) {
      if (row.deleted) continue;
      final nb = await store.notebook(row.id);
      if (nb == null) continue;
      conflicts |= await _putNotebook(api, nb, row.rev, changedNotebooks);
    }
    for (final row in await store.dirtyRows('pages')) {
      if (row.deleted) continue;
      final page = await store.loadPage(row.id);
      if (page == null) continue;
      conflicts |= await _putPage(api, page, row.rev, changedPages, changedNotebooks);
    }
    // Notebooks may have become dirty through page conflict copies.
    for (final row in await store.dirtyRows('notebooks')) {
      if (row.deleted) continue;
      final nb = await store.notebook(row.id);
      if (nb != null) conflicts |= await _putNotebook(api, nb, row.rev, changedNotebooks);
    }
    for (final table in const ['pages', 'notebooks']) {
      for (final row in await store.dirtyRows(table)) {
        if (!row.deleted) continue;
        if (row.rev == 0) {
          await store.purge(table, row.id);
          continue;
        }
        final ok = await api.delete(table, row.id, row.rev);
        if (ok) {
          await store.purge(table, row.id);
        } else {
          // Changed on the server after we deleted it: keep their version.
          conflicts = true;
          final j = await api.get(table, row.id);
          await store.purge(table, row.id);
          if (j != null) {
            if (table == 'pages') {
              final p = InkPage.fromJson(j);
              await store.savePage(p, fromServer: true);
              await _ensureInOrder(p.notebookId, p.id);
              changedPages.add(p.id);
            } else {
              await store.saveNotebook(Notebook.fromJson(j), fromServer: true);
              changedNotebooks.add(row.id);
            }
          }
        }
      }
    }
    return conflicts;
  }

  Future<bool> _putNotebook(NotesApi api, Notebook nb, int rev, Set<String> changed) async {
    final sentAt = nb.updatedAt;
    var res = await api.put('notebooks', nb.id, nb.toWireJson(), rev);
    if (res is PutConflict && (res.tombstone || res.server == null)) {
      // Deleted (or unknown) on the server while edited here: the local edit
      // revives it (If-Match: tombstone rev) or creates it again (0).
      res = await api.put('notebooks', nb.id, nb.toWireJson(), res.tombstone ? _rev(res.server) : 0);
      if (res is PutConflict && res.tombstone) res = await api.put('notebooks', nb.id, nb.toWireJson(), _rev(res.server));
    }
    if (res is PutConflict) {
      final server = res.server != null && !res.tombstone ? Notebook.fromJson(res.server!) : await _fetchNotebook(api, nb.id);
      if (server == null) {
        lastError = 'notebook conflict';
        return true;
      } else {
        final merged = mergeNotebook(nb, server);
        await _saveNotebookDirty(merged);
        changed.add(nb.id);
        res = await api.put('notebooks', merged.id, merged.toWireJson(), server.rev);
        if (res is PutOk) await store.markSynced('notebooks', nb.id, res.rev, expectedUpdatedAt: merged.updatedAt);
        return true;
      }
    }
    if (res is PutOk) await store.markSynced('notebooks', nb.id, res.rev, expectedUpdatedAt: sentAt);
    return res is PutConflict;
  }

  static int _rev(Map<String, dynamic>? j) => (j?['rev'] as num?)?.toInt() ?? 0;

  Future<Notebook?> _fetchNotebook(NotesApi api, String id) async {
    final j = await api.get('notebooks', id);
    return j == null ? null : Notebook.fromJson(j);
  }

  Future<bool> _putPage(NotesApi api, InkPage page, int rev, Set<String> changedPages, Set<String> changedNotebooks) async {
    final sentAt = page.updatedAt;
    try {
      var res = await api.put('pages', page.id, page.toJson(), rev);
      if (res is PutConflict && (res.tombstone || res.server == null)) {
        // Deleted (or unknown) on the server while edited here: keep the
        // handwriting by reviving the page (If-Match: tombstone rev).
        res = await api.put('pages', page.id, page.toJson(), res.tombstone ? _rev(res.server) : 0);
        if (res is PutConflict && res.tombstone) res = await api.put('pages', page.id, page.toJson(), _rev(res.server));
        if (res is PutOk) {
          await store.markSynced('pages', page.id, res.rev, expectedUpdatedAt: sentAt);
          return true;
        }
      }
      if (res is PutConflict) {
        final sj = res.server != null && !res.tombstone ? res.server : await api.get('pages', page.id);
        if (sj == null) {
          lastError = 'page conflict';
          return true;
        }
        final r = resolvePage(page, InkPage.fromJson(sj), newId);
        await _applyResolution(r, changedNotebooks);
        changedPages.add(page.id);
        if (r.localWon) {
          final w = r.winner!;
          final again = await api.put('pages', w.id, w.toJson(), w.rev);
          if (again is PutOk) await store.markSynced('pages', w.id, again.rev, expectedUpdatedAt: (await store.loadPage(w.id))?.updatedAt);
        }
        return true;
      }
      if (res is PutOk) await store.markSynced('pages', page.id, res.rev, expectedUpdatedAt: sentAt);
    } on ApiException catch (e) {
      if (e.status == 413 || e.status == 400) {
        // Too large or rejected by validation: keep it local, do not block the rest.
        lastError = e.status == 413 ? 'page too large' : 'page rejected';
        return false;
      }
      rethrow;
    }
    return false;
  }

  /// Downloads an asset into the local store (used for lazy assets).
  Future<bool> downloadAsset(String id) async {
    if (!enabled) return false;
    try {
      final ok = await _api.downloadAsset(id, store.assetFile(id));
      if (ok) await store.markAssetLocal(id);
      return ok;
    } catch (_) {
      return false;
    }
  }

  @override
  void dispose() {
    stop();
    super.dispose();
  }
}

String newIdForSync() => newId();
