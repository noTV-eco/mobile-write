// Conflict rules from the contract: notebooks merge `pageOrder` by union
// (other fields last-writer-wins by updatedAt); pages are last-writer-wins,
// except that when both sides changed content, the losing side is kept as a
// conflict copy so nothing written by hand is ever lost.
import 'dart:convert';

import '../data/notebook.dart';
import '../ink/model.dart';

int _cmpTime(String a, String b) {
  final da = DateTime.tryParse(a), db = DateTime.tryParse(b);
  if (da == null || db == null) return a.compareTo(b);
  return da.compareTo(db);
}

/// [winner]'s order, plus ids only [other] has, each inserted after its
/// nearest predecessor (in [other]) that is already placed. Ids in [removed]
/// are dropped.
List<String> mergePageOrder(List<String> winner, List<String> other, {Set<String> removed = const {}}) {
  final out = [for (final id in winner) if (!removed.contains(id)) id];
  final seen = out.toSet();
  for (var i = 0; i < other.length; i++) {
    final id = other[i];
    if (seen.contains(id) || removed.contains(id)) continue;
    var at = 0;
    for (var k = i - 1; k >= 0; k--) {
      final idx = out.indexOf(other[k]);
      if (idx >= 0) {
        at = idx + 1;
        break;
      }
    }
    out.insert(at, id);
    seen.add(id);
  }
  return out;
}

/// Merges a locally edited notebook with the newer server copy. The result
/// carries the server rev so the next PUT succeeds.
Notebook mergeNotebook(Notebook local, Notebook server, {Set<String> removedPages = const {}}) {
  final localWins = _cmpTime(local.updatedAt, server.updatedAt) > 0;
  final winner = localWins ? local : server, loser = localWins ? server : local;
  final merged = Notebook.fromJson({
    ...loser.extra,
    ...winner.toJson(),
    'pageOrder': mergePageOrder(winner.pageOrder, loser.pageOrder, removed: removedPages),
    'tags': {...winner.tags, ...loser.tags}.toList(),
    'rev': server.rev,
    'createdAt': _cmpTime(local.createdAt, server.createdAt) <= 0 ? local.createdAt : server.createdAt,
  });
  // Device-local fields (favourite, trash, sort order) never come from the server.
  return Notebook.withLocalFields(merged, local);
}

enum PageOutcome { takeServer, keepLocal, conflictCopy }

class PageResolution {
  const PageResolution(this.outcome, {this.winner, this.conflictCopy, this.localWon = false});
  final PageOutcome outcome;

  /// True when the content under the original id is the local version (it
  /// must be pushed); false when it is the server version (store as synced).
  final bool localWon;

  /// Content to store under the original id.
  final InkPage? winner;

  /// The losing side under a new id (only for [PageOutcome.conflictCopy]).
  final InkPage? conflictCopy;
}

Map<String, String> _itemsById(InkPage p) => {
  for (final s in p.strokes) 's:${s.id}': jsonEncode(s.toJson()),
  for (final o in p.objects) 'o:${o.id}': jsonEncode(o.toJson()),
};

bool _containsAll(Map<String, String> big, Map<String, String> small) {
  for (final e in small.entries) {
    if (big[e.key] != e.value) return false;
  }
  return true;
}

String _meta(InkPage p) => jsonEncode({
  'paper': p.paper.toJson(),
  'background': p.background.toJson(),
  'audio': [for (final a in p.audioMarks) a.toJson()],
});

/// Resolves a page edited locally while the server copy also changed.
PageResolution resolvePage(InkPage local, InkPage server, String Function() newId) {
  final li = _itemsById(local), si = _itemsById(server);
  final sameMeta = _meta(local) == _meta(server);
  // Audio marks are append-only: union them.
  final audioUnion = <String, AudioMark>{
    for (final a in [...server.audioMarks, ...local.audioMarks]) '${a.assetId}@${a.startedAt}': a,
  };
  if (_containsAll(si, li) && (sameMeta || _cmpTime(server.updatedAt, local.updatedAt) >= 0)) {
    // Server already has everything we have.
    return PageResolution(PageOutcome.takeServer, winner: server);
  }
  if (_containsAll(li, si) && (sameMeta || _cmpTime(local.updatedAt, server.updatedAt) > 0)) {
    // We only added to what the server has: keep ours on top of its rev.
    final w = local.deepCopy()..rev = server.rev;
    w.audioMarks
      ..clear()
      ..addAll(audioUnion.values);
    if (server.recognizedText.isNotEmpty && local.recognizedText.isEmpty) w.recognizedText = server.recognizedText;
    return PageResolution(PageOutcome.keepLocal, winner: w, localWon: true);
  }
  final localWins = _cmpTime(local.updatedAt, server.updatedAt) > 0;
  final winner = (localWins ? local : server).deepCopy()..rev = server.rev;
  final loser = localWins ? server : local;
  final copy = loser.deepCopy(id: newId());
  final j = copy.toJson()..['conflictOf'] = local.id;
  return PageResolution(
    PageOutcome.conflictCopy,
    winner: winner,
    conflictCopy: InkPage.fromJson(j)..rev = 0,
    localWon: localWins,
  );
}
