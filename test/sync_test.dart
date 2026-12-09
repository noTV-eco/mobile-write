import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:noemt_write/data/library.dart';
import 'package:noemt_write/data/local_store.dart';
import 'package:noemt_write/data/notebook.dart';
import 'package:noemt_write/ink/model.dart';
import 'package:noemt_write/sync/notes_api.dart';
import 'package:noemt_write/sync/sync_engine.dart';

import 'support/fake_notes_server.dart';
import 'support/test_services.dart';

const origin = 'https://write.noemt.dev';

class Device {
  Device._(this.store, this.engine) : library = Library(store);
  final LocalStore store;
  final SyncEngine engine;
  final Library library;

  static Future<Device> create(FakeNotesServer server) async {
    final store = await openTestStore();
    final engine = SyncEngine(
      store: store,
      api: () => NotesApi(origin: origin, client: server.client, headers: () => {'Origin': origin, 'X-SSO-Cookie': 'test-cookie'}),
    );
    engine.enabled = true;
    return Device._(store, engine);
  }

  Future<void> sync() => engine.syncNow();

  Future<InkPage> page(String id) async => (await store.loadPage(id))!;

  Future<void> draw(String pageId, String strokeId, {double x = 10}) async {
    final p = await page(pageId);
    p.strokes.add(
      InkStroke(
        id: strokeId,
        tool: 'pen',
        color: '#202124',
        alpha: 1,
        width: 2,
        points: [InkPoint(x, 10, 0.5, 0, 0), InkPoint(x + 20, 30, 0.6, 0, 8)],
        ts: 1,
      ),
    );
    p.updatedAt = DateTime.now().toUtc().toIso8601String();
    await store.savePage(p);
  }
}

Future<void> tick() => Future<void>.delayed(const Duration(milliseconds: 5));

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late FakeNotesServer server;

  setUp(() => server = FakeNotesServer());

  test('pushes a new notebook and page; server timestamps and revs come back', () async {
    final a = await Device.create(server);
    final nb = await a.library.createNotebook(title: 'Maths', subject: 'School');
    await a.draw(nb.pageOrder.first, 's1');
    await a.sync();
    expect(a.engine.status, SyncStatus.idle, reason: a.engine.lastError);
    final snb = server.object('notebook', nb.id)!;
    expect(snb['title'], 'Maths');
    expect(snb['createdAt'], isA<int>());
    expect(snb['pageOrder'], [nb.pageOrder.first]);
    final sp = server.object('page', nb.pageOrder.first)!;
    expect((sp['strokes'] as List).single['id'], 's1');
    expect(await a.store.dirtyRows('notebooks'), isEmpty);
    expect(await a.store.dirtyRows('pages'), isEmpty);
    expect((await a.store.syncRow('pages', nb.pageOrder.first))!.rev, 1);
    expect(await a.engine.pendingCount(), 0);
  });

  test('a second device pulls everything, paging through hasMore', () async {
    server = FakeNotesServer(feedPage: 2);
    final a = await Device.create(server);
    final nb = await a.library.createNotebook(title: 'Long');
    await a.library.addPage(nb);
    await a.library.addPage(nb);
    await a.draw(nb.pageOrder.last, 'last');
    await a.sync();
    final b = await Device.create(server);
    await b.sync();
    final got = (await b.store.notebook(nb.id))!;
    expect(got.title, 'Long');
    expect(got.pageOrder, hasLength(3));
    expect((await b.page(got.pageOrder.last)).strokes.single.id, 'last');
    expect(server.log.where((l) => l.startsWith('GET /api/notes/changes')).length, greaterThan(2));
  });

  test('concurrent page additions merge pageOrder by union on 409', () async {
    final a = await Device.create(server);
    final nb = await a.library.createNotebook(title: 'Shared');
    await a.sync();
    final b = await Device.create(server);
    await b.sync();
    final pa = await a.library.addPage((await a.store.notebook(nb.id))!);
    final pb = await b.library.addPage((await b.store.notebook(nb.id))!);
    await a.sync();
    await b.sync();
    await a.sync();
    final sa = (await a.store.notebook(nb.id))!.pageOrder, sb = (await b.store.notebook(nb.id))!.pageOrder;
    expect(sa.toSet(), {nb.pageOrder.first, pa.id, pb.id});
    expect(sa, sb);
    expect(server.object('notebook', nb.id)!['pageOrder'], sa);
  });

  test('both devices edit the same page: winner keeps the id, loser becomes a conflict copy', () async {
    final a = await Device.create(server);
    final nb = await a.library.createNotebook(title: 'Conflict');
    final pid = nb.pageOrder.first;
    await a.sync();
    final b = await Device.create(server);
    await b.sync();
    await a.draw(pid, 'from-a');
    await tick();
    await b.draw(pid, 'from-b', x: 100);
    await a.sync();
    await b.sync();
    await a.sync();
    expect(b.engine.conflictCopies, 1);
    final order = (await b.store.notebook(nb.id))!.pageOrder;
    expect(order, hasLength(2));
    final all = <String>{};
    for (final id in order) {
      all.addAll((await b.page(id)).strokes.map((s) => s.id));
    }
    expect(all, containsAll(['from-a', 'from-b']), reason: 'no handwriting is lost');
    expect((await a.store.notebook(nb.id))!.pageOrder, order);
  });

  test('device-local favourite and trash survive a server update', () async {
    final a = await Device.create(server);
    final nb = await a.library.createNotebook(title: 'Old');
    await a.sync();
    final local = (await a.store.notebook(nb.id))!..favorite = true;
    await a.store.saveNotebook(local);
    await a.sync();
    expect(server.object('notebook', nb.id)!.containsKey('favorite'), isFalse, reason: 'server keeps contract fields only');
    final cur = server.object('notebook', nb.id)!;
    server.serverPut('notebook', nb.id, {...cur, 'title': 'Renamed'});
    await a.sync();
    final after = (await a.store.notebook(nb.id))!;
    expect(after.title, 'Renamed');
    expect(after.favorite, isTrue);
  });

  test('edited here, deleted there: the handwriting is kept as a new page', () async {
    final a = await Device.create(server);
    final nb = await a.library.createNotebook(title: 'Keep');
    final pid = nb.pageOrder.first;
    await a.sync();
    await a.draw(pid, 'precious');
    server.serverDelete('page', pid);
    await a.sync();
    final order = (await a.store.notebook(nb.id))!.pageOrder;
    expect(order, isNot(contains(pid)));
    expect(order, hasLength(1));
    expect((await a.page(order.single)).strokes.single.id, 'precious');
    expect(server.object('page', order.single), isNotNull);
  });

  test('a push that meets a tombstone revives the object with the tombstone rev', () async {
    final a = await Device.create(server);
    final nb = await a.library.createNotebook(title: 'Race');
    final pid = nb.pageOrder.first;
    await a.sync();
    await a.draw(pid, 'late');
    server.serverDelete('page', pid);
    // The pull already happened before the delete (race): skip the tombstone.
    await a.store.setValue('sync.cursor', server.cursor);
    await a.sync();
    expect(server.isTombstone('page', pid), isFalse);
    expect(server.object('page', pid)!['rev'], 3);
    expect(((server.object('page', pid)!['strokes']) as List).single['id'], 'late');
  });

  test('notebook deletion tombstones its pages on other devices', () async {
    final a = await Device.create(server);
    final nb = await a.library.createNotebook(title: 'Gone');
    await a.sync();
    final b = await Device.create(server);
    await b.sync();
    await a.store.deleteNotebook(nb.id);
    await a.sync();
    expect(server.isTombstone('notebook', nb.id), isTrue);
    expect(server.isTombstone('page', nb.pageOrder.first), isTrue);
    await b.sync();
    expect(await b.store.notebook(nb.id), isNull);
    expect(await b.store.loadPage(nb.pageOrder.first), isNull);
  });

  test('asset upload resumes from the server Upload-Offset after a dropped chunk', () async {
    final a = await Device.create(server);
    final bytes = Uint8List(assetChunk + 300000);
    bytes.setAll(0, utf8.encode('%PDF-1.4'));
    for (var i = 8; i < bytes.length; i++) {
      bytes[i] = i % 251;
    }
    final id = await a.store.putAsset(bytes, 'application/pdf');
    // First chunk succeeds (202), the second one loses the connection.
    server.dropChunkAt = assetChunk;
    final nb = await a.library.createNotebook(title: 'PDF');
    await a.sync();
    expect(a.engine.status, SyncStatus.offline);
    expect(server.assets.containsKey(id), isFalse);
    expect(server.partial[id]!.length, assetChunk);
    a.engine.failures = 0;
    await a.sync();
    expect(a.engine.status, SyncStatus.idle, reason: a.engine.lastError);
    expect(server.assets[id], bytes);
    final puts = server.log.where((l) => l == 'PUT /api/notes/assets/$id').length;
    expect(puts, 3, reason: 'chunk 1, dropped chunk 2, resumed chunk 2 (chunk 1 not resent)');
    expect(server.object('notebook', nb.id), isNotNull);
  });

  test('a rejected asset does not block notebooks and pages', () async {
    final a = await Device.create(server);
    final id = await a.store.putAsset(utf8.encode('not a pdf'), 'application/pdf');
    final nb = await a.library.createNotebook(title: 'Still syncs');
    await a.sync();
    expect(a.engine.status, SyncStatus.idle);
    expect(server.object('notebook', nb.id), isNotNull);
    expect(a.engine.rejectedAssets, {id});
  });

  test('an unknown cursor falls back to a full listing', () async {
    final a = await Device.create(server);
    final nb = await a.library.createNotebook(title: 'X');
    await a.sync();
    final b = await Device.create(server);
    await b.store.setValue('sync.cursor', 'bogus');
    await b.sync();
    expect(b.engine.status, SyncStatus.idle);
    expect(await b.store.notebook(nb.id), isNotNull);
  });

  test('401 signs out and reports it', () async {
    final a = await Device.create(server);
    var called = false;
    a.engine.onUnauthorized = () => called = true;
    server.requiredCookie = 'other';
    await a.sync();
    expect(called, isTrue);
    expect(a.engine.status, SyncStatus.signedOut);
    expect(a.engine.enabled, isFalse);
  });

  test('server errors back off and keep local data dirty', () async {
    final a = await Device.create(server);
    await a.library.createNotebook(title: 'Offline');
    server.failWith = 503;
    await a.sync();
    expect(a.engine.status, SyncStatus.error);
    expect(a.engine.failures, 1);
    expect(await a.store.dirtyRows('notebooks'), hasLength(1));
    expect(a.engine.backoffDelay(1), const Duration(seconds: 2));
    expect(a.engine.backoffDelay(3), const Duration(seconds: 8));
    expect(a.engine.backoffDelay(30), const Duration(minutes: 5));
    a.engine.stop();
  });

  group('NotesApi', () {
    test('428 and 409 both become a conflict carrying the server copy', () async {
      for (final status in [409, 428]) {
        final api = NotesApi(
          origin: origin,
          client: MockClient((_) async => http.Response(jsonEncode({'error': 'x', 'current': {'id': 'n', 'rev': 4, 'deleted': true}}), status)),
          headers: () => {},
        );
        final r = await api.put('notebooks', 'n', {'id': 'n'}, 1);
        expect(r, isA<PutConflict>());
        expect((r as PutConflict).tombstone, isTrue);
        expect(r.server!['rev'], 4);
      }
    });

    test('large page bodies are gzip-encoded', () async {
      late http.Request seen;
      final api = NotesApi(
        origin: origin,
        client: MockClient((r) async {
          seen = r;
          return http.Response(jsonEncode({'rev': 1}), 201);
        }),
        headers: () => {},
      );
      await api.put('pages', 'p', {'id': 'p', 'notebookId': 'n', 'recognizedText': 'x' * 100000}, 0);
      expect(seen.headers['Content-Encoding'], 'gzip');
      expect(seen.headers['If-Match'], '0');
    });

    test('parseSse yields changed events and ignores pings', () async {
      final events = await parseSse(
        Stream.fromIterable([': ping\n\n', 'data: {"type":"changed",', '"cursor":"c1.5"}\n\n', 'data: not json\n\n', 'event: changed\ndata: {"cursor":"c1.6"}\n\n']),
      ).toList();
      expect(events.map((e) => e['cursor']), ['c1.5', 'c1.6']);
      expect(events.every((e) => e['type'] == 'changed'), isTrue);
    });
  });

  test('Notebook wire JSON uses epoch ms createdAt and no updatedAt', () {
    final nb = Notebook(id: 'n', title: 't', createdAt: '2026-01-02T03:04:05.000Z');
    final j = nb.toWireJson();
    expect(j['createdAt'], DateTime.utc(2026, 1, 2, 3, 4, 5).millisecondsSinceEpoch);
    expect(j.containsKey('updatedAt'), isFalse);
    final back = Notebook.fromJson({'id': 'n', 'createdAt': 1700000000000, 'updatedAt': 1700000000001});
    expect(back.updatedAt, '2023-11-14T22:13:20.001Z');
  });
}
