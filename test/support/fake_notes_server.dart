// In-process fake of the Write notes API, mirroring the real server
// (plugins/write branch `server`, server/notes.mjs + ARCHITECTURE.md
// "Contract details"): opaque `c1.<n>` cursors with `hasMore`, If-Match
// revisions (201/200, 409/428 with `current`, tombstones 410 and revival),
// notebook deletion tombstoning its pages, server-set epoch-ms timestamps,
// notebooks reduced to the contract fields, page extra fields kept, and
// resumable sha256-verified asset uploads (202 + Upload-Offset, 409 {offset},
// 422/415, HEAD 404 with Upload-Offset).
import 'dart:convert';
import 'dart:io' show gzip;
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

class _Obj {
  _Obj(this.kind, this.id, this.rev, this.seq, this.updatedAt, this.data, {this.parent});
  final String kind, id;
  int rev, seq, updatedAt;
  bool deleted = false;
  Map<String, dynamic>? data;
  String? parent;
}

class FakeNotesServer {
  FakeNotesServer({this.feedPage = 1000});

  /// Items per changes response (the real server uses 1000).
  final int feedPage;
  final Map<String, _Obj> _objs = {};
  final Map<String, Uint8List> assets = {};
  final Map<String, List<int>> partial = {};
  int _seq = 0;
  int clock = 1700000000000;

  /// Request log `METHOD path` for assertions.
  final List<String> log = [];

  /// When set, returns this status for every request (e.g. 401, 503).
  int? failWith;

  /// Drops the connection once on the asset chunk starting at this offset.
  int? dropChunkAt;

  String? requiredCookie = 'test-cookie';

  late final http.Client client = MockClient(_handle);

  static const _sha = r'^[0-9a-f]{64}$';
  static const _notebookFields = ['title', 'subject', 'cover', 'pageOrder', 'tags'];

  Map<String, dynamic>? object(String kind, String id) {
    final o = _objs['$kind/$id'];
    return o == null || o.deleted ? null : _decode(o);
  }

  bool isTombstone(String kind, String id) => _objs['$kind/$id']?.deleted == true;

  /// Simulates another device writing directly on the server.
  Map<String, dynamic> serverPut(String kind, String id, Map<String, dynamic> body) {
    final cur = _objs['$kind/$id'];
    final r = _put(kind, id, body, cur?.rev ?? 0);
    return r.$2;
  }

  void serverDelete(String kind, String id) => _remove(kind, id, null);

  Map<String, dynamic> _decode(_Obj o) => {...?o.data, 'id': o.id, 'rev': o.rev, 'updatedAt': o.updatedAt};

  Map<String, dynamic> _tomb(_Obj o) => {
    'id': o.id,
    'rev': o.rev,
    'deleted': true,
    'updatedAt': o.updatedAt,
    if (o.parent != null) (o.kind == 'page' ? 'notebookId' : 'parentId'): o.parent,
  };

  Map<String, dynamic>? _copy(_Obj? o) => o == null ? null : (o.deleted ? _tomb(o) : _decode(o));

  (int, Map<String, dynamic>) _put(String kind, String id, Map<String, dynamic> body, int? expected) {
    final key = '$kind/$id';
    final cur = _objs[key];
    if (cur != null && expected == null) return (428, {'error': 'If-Match required', 'current': _copy(cur)});
    if (cur != null ? expected != cur.rev : (expected != null && expected != 0)) {
      return (409, {'error': 'Revision conflict', 'current': _copy(cur)});
    }
    final rest = Map<String, dynamic>.of(body)
      ..remove('rev')
      ..remove('updatedAt');
    final now = ++clock;
    Map<String, dynamic> record;
    String? parent;
    if (kind == 'notebook') {
      final prev = cur != null && !cur.deleted ? cur.data! : const <String, dynamic>{};
      record = {
        'id': id,
        'title': rest['title'] ?? prev['title'] ?? '',
        'subject': rest['subject'] ?? prev['subject'] ?? '',
        'cover': rest['cover'] ?? prev['cover'],
        'pageOrder': rest['pageOrder'] ?? prev['pageOrder'] ?? [],
        'tags': rest['tags'] ?? prev['tags'] ?? [],
        'createdAt': prev['createdAt'] ?? (rest['createdAt'] is num ? rest['createdAt'] : now),
      };
    } else {
      record = {
        'id': id,
        'notebookId': rest['notebookId'],
        'paper': rest['paper'] ?? {'template': 'blank', 'size': {'w': 595, 'h': 842}, 'color': '#ffffff'},
        'background': rest['background'] ?? {'type': 'none'},
        'strokes': rest['strokes'] ?? [],
        'objects': rest['objects'] ?? [],
        'recognizedText': rest['recognizedText'] ?? '',
        if (rest['audioMarks'] != null) 'audioMarks': rest['audioMarks'],
      };
      for (final e in rest.entries) {
        if (!record.containsKey(e.key)) record[e.key] = e.value;
      }
      parent = rest['notebookId'] as String?;
    }
    final rev = (cur?.rev ?? 0) + 1;
    final o = _Obj(kind, id, rev, ++_seq, now, record, parent: parent);
    _objs[key] = o;
    return (cur == null ? 201 : 200, {...record, 'rev': rev, 'updatedAt': now});
  }

  (int, Map<String, dynamic>) _remove(String kind, String id, int? expected) {
    final cur = _objs['$kind/$id'];
    if (cur == null) return (404, {'error': 'Not found'});
    if (expected != null && expected != cur.rev) return (409, {'error': 'Revision conflict', 'current': _copy(cur)});
    if (cur.deleted) return (200, _tomb(cur));
    void kill(_Obj o) {
      o
        ..deleted = true
        ..rev += 1
        ..updatedAt = ++clock
        ..seq = ++_seq
        ..data = null;
    }

    kill(cur);
    if (kind == 'notebook') {
      for (final p in _objs.values.where((o) => o.kind == 'page' && o.parent == id && !o.deleted).toList()) {
        kill(p);
      }
    }
    return (200, _tomb(cur));
  }

  /// A feed cursor at the current end (what the first SSE event carries).
  String get cursor => 'c1.${_seq.toRadixString(36)}';

  http.Response _json(int status, Object? body, [Map<String, String> headers = const {}]) =>
      http.Response(jsonEncode(body), status, headers: {'content-type': 'application/json', ...headers});

  Future<http.Response> _handle(http.Request req) async {
    final path = req.url.path;
    log.add('${req.method} $path');
    if (failWith != null) return _json(failWith!, {'error': 'fail'});
    final cookie = req.headers['X-SSO-Cookie'] ?? req.headers['x-sso-cookie'];
    if (requiredCookie != null && cookie != requiredCookie) return _json(401, {'error': 'Unauthorized'});
    if (req.method != 'GET' && req.method != 'HEAD' && req.headers['Origin'] != 'https://write.noemt.dev') {
      return _json(403, {'error': 'Untrusted origin'});
    }
    if (path == '/api/notes/changes') {
      final raw = req.url.queryParameters['cursor'];
      int after = 0;
      if (raw != null) {
        final m = RegExp(r'^c1\.([0-9a-z]{1,12})$').firstMatch(raw);
        if (m == null) return _json(400, {'error': 'Invalid cursor'});
        after = int.parse(m.group(1)!, radix: 36);
      }
      final rows = _objs.values.where((o) => o.seq > after).toList()..sort((a, b) => a.seq.compareTo(b.seq));
      final page = rows.take(feedPage).toList();
      final last = page.isEmpty ? after : page.last.seq;
      return _json(200, {
        'cursor': 'c1.${last.toRadixString(36)}',
        'hasMore': page.length == feedPage,
        'items': [
          for (final o in page)
            {
              'id': o.id,
              'kind': o.kind,
              'rev': o.rev,
              'deleted': o.deleted,
              'updatedAt': o.updatedAt,
              if (o.parent != null) 'parentId': o.parent,
            },
        ],
      });
    }
    final m = RegExp(r'^/api/notes/(notebooks|pages|assets)/([^/]+)$').firstMatch(path);
    if (m == null) return _json(404, {'error': 'Not found'});
    final kind = m.group(1)!, id = m.group(2)!;
    if (kind == 'assets') return _asset(req, id);
    final k = kind == 'notebooks' ? 'notebook' : 'page';
    switch (req.method) {
      case 'GET':
        final o = _objs['$k/$id'];
        if (o == null) return _json(404, {'error': 'Not found'});
        if (o.deleted) return _json(410, _tomb(o));
        return _json(200, _decode(o), {'etag': '"${o.rev}"'});
      case 'PUT':
        final raw = req.headers['Content-Encoding'] == 'gzip' ? gzip.decode(req.bodyBytes) : req.bodyBytes;
        final body = (jsonDecode(utf8.decode(raw)) as Map).cast<String, dynamic>();
        if (body['id'] != null && body['id'] != id) return _json(400, {'error': 'id does not match the URL'});
        if (k == 'page' && body['notebookId'] is! String) return _json(400, {'error': 'notebookId is required'});
        if (k == 'notebook' && body['createdAt'] != null && body['createdAt'] is! num) return _json(400, {'error': 'Invalid createdAt'});
        if (k == 'page') {
          for (final s in (body['strokes'] as List? ?? const [])) {
            if (!const {'pen', 'pencil', 'marker', 'highlighter', 'brush'}.contains(s['t']) || !RegExp(r'^#[0-9A-Fa-f]{6}$').hasMatch('${s['c']}')) {
              return _json(400, {'error': 'Invalid stroke'});
            }
          }
        }
        final ifMatch = req.headers['If-Match'];
        final expected = ifMatch != null ? int.parse(ifMatch.replaceAll('"', '')) : (body['rev'] as num?)?.toInt();
        final (status, value) = _put(k, id, body, expected);
        return _json(status, value, status < 300 ? {'etag': '"${value['rev']}"'} : const {});
      case 'DELETE':
        final ifMatch = req.headers['If-Match'];
        final (status, value) = _remove(k, id, ifMatch == null ? null : int.parse(ifMatch));
        return _json(status, value);
    }
    return _json(405, {'error': 'Method not allowed'});
  }

  Future<http.Response> _asset(http.Request req, String id) async {
    if (!RegExp(_sha).hasMatch(id)) return _json(400, {'error': 'Asset id must be the sha256 hex of its content'});
    if (req.method == 'HEAD' || req.method == 'GET') {
      final a = assets[id];
      if (a == null) return http.Response('', 404, headers: {'upload-offset': '${partial[id]?.length ?? 0}'});
      return http.Response.bytes(req.method == 'HEAD' ? const [] : a, 200, headers: {'content-length': '${a.length}'});
    }
    if (req.method != 'PUT') return _json(405, {'error': 'Method not allowed'});
    if (assets.containsKey(id)) return _json(200, {'id': id, 'size': assets[id]!.length, 'complete': true});
    final range = req.headers['Content-Range'];
    var bytes = req.bodyBytes;
    if (range != null) {
      final r = RegExp(r'^bytes (\d+)-(\d+)/(\d+)$').firstMatch(range);
      if (r == null) return _json(400, {'error': 'Invalid Content-Range'});
      final start = int.parse(r.group(1)!), end = int.parse(r.group(2)!), total = int.parse(r.group(3)!);
      final have = partial[id]?.length ?? 0;
      if (start != have) return _json(409, {'error': 'Upload offset mismatch', 'offset': have}, {'upload-offset': '$have'});
      if (dropChunkAt == start) {
        dropChunkAt = null;
        throw http.ClientException('connection reset');
      }
      (partial[id] ??= []).addAll(bytes);
      if (end + 1 < total) return _json(202, {'id': id, 'offset': end + 1, 'complete': false}, {'upload-offset': '${end + 1}'});
      bytes = Uint8List.fromList(partial.remove(id)!);
    }
    if (sha256.convert(bytes).toString() != id) return _json(422, {'error': 'sha256 mismatch'});
    final head = bytes.take(4).toList();
    final okType = (head.length == 4 && String.fromCharCodes(head) == '%PDF') || (head.length >= 4 && head[0] == 0x89 && head[1] == 0x50);
    if (!okType) return _json(415, {'error': 'Unsupported type'});
    assets[id] = bytes;
    return _json(201, {'id': id, 'size': bytes.length, 'contentType': 'application/pdf', 'complete': true});
  }
}
