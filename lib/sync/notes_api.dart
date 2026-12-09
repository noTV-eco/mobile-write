// HTTP client for the notes sync API (ARCHITECTURE.md, "Notes sync API").
import 'dart:async';
import 'dart:convert';
import 'dart:io' show File, gzip;
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:http/http.dart' as http;

class UnauthorizedException implements Exception {
  const UnauthorizedException();
  @override
  String toString() => 'Unauthorized';
}

class ApiException implements Exception {
  const ApiException(this.status, [this.message = '']);
  final int status;
  final String message;
  @override
  String toString() => 'ApiException($status) $message';
}

class ChangeItem {
  const ChangeItem({required this.id, required this.kind, required this.rev, required this.deleted, this.updatedAt, this.parentId});
  final String id, kind;
  final int rev;
  final bool deleted;
  final String? updatedAt, parentId;

  factory ChangeItem.fromJson(Map<String, dynamic> j) => ChangeItem(
    id: j['id'] as String,
    kind: j['kind'] as String,
    rev: (j['rev'] as num?)?.toInt() ?? 0,
    deleted: j['deleted'] == true,
    updatedAt: j['updatedAt'] == null ? null : '${j['updatedAt']}',
    parentId: j['parentId'] as String?,
  );
}

class ChangesResult {
  const ChangesResult(this.cursor, this.items, {this.more = false});
  final String cursor;
  final List<ChangeItem> items;

  /// The server returns at most 1000 items and sets `hasMore: true` when the
  /// caller must ask again with the returned cursor.
  final bool more;
}

sealed class PutResult {
  const PutResult();
}

class PutOk extends PutResult {
  const PutOk(this.rev, this.body);
  final int rev;
  final Map<String, dynamic>? body;
}

class PutConflict extends PutResult {
  const PutConflict(this.server);

  /// The current server copy: the object, a tombstone `{id, rev, deleted: true}`
  /// or null when the object does not exist (any more).
  final Map<String, dynamic>? server;

  bool get tombstone => server?['deleted'] == true;
}

/// The server rejected an asset for good (bad hash 422, type 415, quota 507);
/// retrying the same bytes cannot succeed.
class AssetRejected implements Exception {
  const AssetRejected(this.status);
  final int status;
  @override
  String toString() => 'AssetRejected($status)';
}

/// Pages bigger than this are rejected by the server (8 MiB).
const pageSizeCap = 8 * 1024 * 1024;
const assetChunk = 4 * 1024 * 1024;

class NotesApi {
  NotesApi({required this.origin, required http.Client client, required this.headers}) : _http = client;

  final String origin;
  final http.Client _http;
  final Map<String, String> Function() headers;
  static const _timeout = Duration(seconds: 30);

  Uri _u(String path, [Map<String, String>? q]) => Uri.parse('$origin/api/notes$path').replace(queryParameters: q);

  Map<String, String> _h([Map<String, String>? extra]) => {...headers(), 'Accept': 'application/json', ...?extra};

  void _check(http.BaseResponse r, {List<int> ok = const [200, 201, 204]}) {
    if (r.statusCode == 401) throw const UnauthorizedException();
    if (!ok.contains(r.statusCode)) throw ApiException(r.statusCode);
  }

  Map<String, dynamic>? _json(String body) {
    if (body.isEmpty) return null;
    try {
      final v = jsonDecode(body);
      return v is Map ? v.cast<String, dynamic>() : null;
    } catch (_) {
      return null;
    }
  }

  Future<ChangesResult> changes(String? cursor) async {
    final r = await _http.get(_u('/changes', cursor == null ? null : {'cursor': cursor}), headers: _h()).timeout(_timeout);
    _check(r);
    final j = _json(r.body) ?? (throw const ApiException(502, 'bad changes body'));
    return ChangesResult(
      (j['cursor'] ?? '').toString(),
      [for (final i in (j['items'] as List?) ?? const []) ChangeItem.fromJson((i as Map).cast<String, dynamic>())],
      more: j['hasMore'] == true,
    );
  }

  Future<Map<String, dynamic>?> get(String kind, String id) async {
    final r = await _http.get(_u('/$kind/$id'), headers: _h()).timeout(_timeout);
    if (r.statusCode == 404 || r.statusCode == 410) return null;
    _check(r);
    return _json(r.body);
  }

  /// PUT with optimistic concurrency. New objects use rev 0.
  Future<PutResult> put(String kind, String id, Map<String, dynamic> body, int rev) async {
    List<int> bytes = utf8.encode(jsonEncode({...body, 'rev': rev}));
    final headers = _h({'Content-Type': 'application/json', 'If-Match': '$rev'});
    if (bytes.length > 64 * 1024) {
      bytes = gzip.encode(bytes);
      headers['Content-Encoding'] = 'gzip';
    }
    if (kind == 'pages' && bytes.length > pageSizeCap) throw const ApiException(413, 'page too large');
    final r = await _http.put(_u('/$kind/$id'), headers: headers, body: bytes).timeout(_timeout);
    if (r.statusCode == 401) throw const UnauthorizedException();
    // 409 = revision mismatch, 428 = update without precondition (both carry `current`).
    if (r.statusCode == 409 || r.statusCode == 412 || r.statusCode == 428) {
      final j = _json(r.body);
      final server = j == null ? null : (j['current'] is Map ? (j['current'] as Map).cast<String, dynamic>() : (j['id'] is String ? j : null));
      return PutConflict(server);
    }
    _check(r);
    final j = _json(r.body);
    final etag = r.headers['etag']?.replaceAll('"', '');
    final newRev = (j?['rev'] as num?)?.toInt() ?? int.tryParse(etag ?? '') ?? rev + 1;
    return PutOk(newRev, j);
  }

  /// DELETE (tombstone). Returns false on a revision conflict.
  Future<bool> delete(String kind, String id, int rev) async {
    final r = await _http.delete(_u('/$kind/$id'), headers: _h({'If-Match': '$rev'})).timeout(_timeout);
    if (r.statusCode == 401) throw const UnauthorizedException();
    if (r.statusCode == 409 || r.statusCode == 412) return false;
    if (r.statusCode == 404 || r.statusCode == 410) return true;
    _check(r);
    return true;
  }

  /// Bytes of the asset the server already holds: total when complete,
  /// a partial offset when an upload was interrupted, 0 when unknown.
  Future<(int offset, bool complete)> headAsset(String id, int total) async {
    final r = await _http.head(_u('/assets/$id'), headers: _h()).timeout(_timeout);
    if (r.statusCode == 401) throw const UnauthorizedException();
    if (r.statusCode == 200) return (total, true);
    // Incomplete or unknown: 404 with `Upload-Offset: <bytes received>`.
    final upload = int.tryParse(r.headers['upload-offset'] ?? '') ?? 0;
    if (r.statusCode == 404) return (upload.clamp(0, total), false);
    _check(r);
    return (0, false);
  }

  /// Uploads [bytes] from [start] in chunks; [onProgress] persists the acked
  /// offset so an interrupted upload resumes there.
  Future<void> uploadAsset(String id, Uint8List bytes, String mime, {int start = 0, Future<void> Function(int offset)? onProgress}) async {
    var offset = start;
    if (offset >= bytes.length && bytes.isNotEmpty) offset = 0;
    do {
      final end = math.min(bytes.length, offset + assetChunk);
      final single = offset == 0 && end == bytes.length;
      final headers = _h({
        'Content-Type': mime,
        if (!single) 'Content-Range': 'bytes $offset-${end - 1}/${bytes.length}',
      });
      final r = await _http.put(_u('/assets/$id'), headers: headers, body: Uint8List.sublistView(bytes, offset, end)).timeout(const Duration(minutes: 2));
      if (r.statusCode == 401) throw const UnauthorizedException();
      // Already complete: nothing more to send.
      if (r.statusCode == 200) {
        await onProgress?.call(bytes.length);
        return;
      }
      if (r.statusCode == 409) {
        // The server holds a different number of bytes: continue from there.
        final server = int.tryParse(r.headers['upload-offset'] ?? '') ?? (_json(r.body)?['offset'] as num?)?.toInt();
        if (server == null || server < 0 || server > bytes.length || server == offset) throw ApiException(409, 'upload offset');
        offset = server;
        await onProgress?.call(offset);
        continue;
      }
      if (r.statusCode == 415 || r.statusCode == 422 || r.statusCode == 507) {
        await onProgress?.call(0);
        throw AssetRejected(r.statusCode);
      }
      if (r.statusCode != 201 && r.statusCode != 202) throw ApiException(r.statusCode);
      offset = int.tryParse(r.headers['upload-offset'] ?? '') ?? end;
      await onProgress?.call(offset);
      if (r.statusCode == 201) return;
    } while (offset < bytes.length);
  }

  Future<bool> downloadAsset(String id, File target) async {
    final req = http.Request('GET', _u('/assets/$id'))..headers.addAll(_h({'Accept': '*/*'}));
    final r = await _http.send(req).timeout(_timeout);
    if (r.statusCode == 401) throw const UnauthorizedException();
    if (r.statusCode != 200) return false;
    final tmp = File('${target.path}.part');
    final sink = tmp.openWrite();
    await r.stream.pipe(sink);
    await tmp.rename(target.path);
    return true;
  }

  /// Server-sent events: yields the cursor of each `changed` event.
  Stream<String> events() async* {
    final req = http.Request('GET', _u('/events'))..headers.addAll(_h({'Accept': 'text/event-stream'}));
    final r = await _http.send(req);
    if (r.statusCode == 401) throw const UnauthorizedException();
    if (r.statusCode != 200) throw ApiException(r.statusCode);
    yield* parseSse(r.stream.transform(utf8.decoder)).where((e) => e['type'] == 'changed').map((e) => (e['cursor'] ?? '').toString());
  }
}

/// Parses an SSE text stream into JSON `data:` payloads (multi-line data is
/// joined; comments and non-JSON data are ignored).
Stream<Map<String, dynamic>> parseSse(Stream<String> chunks) async* {
  var buffer = '';
  final data = <String>[];
  String? eventName;
  await for (final chunk in chunks) {
    buffer += chunk;
    while (true) {
      final nl = buffer.indexOf('\n');
      if (nl < 0) break;
      var line = buffer.substring(0, nl);
      buffer = buffer.substring(nl + 1);
      if (line.endsWith('\r')) line = line.substring(0, line.length - 1);
      if (line.isEmpty) {
        if (data.isNotEmpty) {
          try {
            final v = jsonDecode(data.join('\n'));
            if (v is Map) {
              final m = v.cast<String, dynamic>();
              if (eventName != null && !m.containsKey('type')) m['type'] = eventName;
              yield m;
            }
          } catch (_) {}
        }
        data.clear();
        eventName = null;
      } else if (line.startsWith(':')) {
        continue;
      } else if (line.startsWith('data:')) {
        data.add(line.substring(5).trimLeft());
      } else if (line.startsWith('event:')) {
        eventName = line.substring(6).trim();
      }
    }
  }
}
