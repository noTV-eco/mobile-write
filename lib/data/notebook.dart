// Notebook metadata per the notes sync API. Contract fields are typed; the
// additive optional fields documented in ARCHITECTURE.md ("Mobile extension
// fields") are typed too; anything else passes through in [extra].
import '../ink/model.dart';

class Notebook {
  Notebook({
    required this.id,
    required this.title,
    this.subject = '',
    this.cover,
    List<String>? pageOrder,
    String? createdAt,
    String? updatedAt,
    this.rev = 0,
    List<String>? tags,
    this.favorite = false,
    this.trashedAt,
    this.sortIndex,
    this.defaultTemplate,
    this.defaultSize,
    this.extra = const {},
  }) : pageOrder = pageOrder ?? [],
       tags = tags ?? [],
       createdAt = createdAt ?? _now(),
       updatedAt = updatedAt ?? _now();

  static String _now() => DateTime.now().toUtc().toIso8601String();

  final String id;
  String title;
  String subject;

  /// `#RRGGBB` colour, or `asset:{sha256}` for an image cover.
  String? cover;
  List<String> pageOrder;
  String createdAt;
  String updatedAt;
  int rev;
  List<String> tags;

  // Mobile extension fields (optional, additive).
  bool favorite;
  String? trashedAt;
  double? sortIndex;
  String? defaultTemplate;
  PaperSize? defaultSize;
  final Map<String, dynamic> extra;

  bool get trashed => trashedAt != null;
  void touch() => updatedAt = _now();

  static const _known = {
    'id', 'title', 'subject', 'cover', 'pageOrder', 'createdAt', 'updatedAt', 'rev', 'tags',
    'favorite', 'trashedAt', 'sortIndex', 'defaultPaper',
  };

  Map<String, dynamic> toJson() => {
    ...extra,
    'id': id,
    'title': title,
    'subject': subject,
    'cover': cover,
    'pageOrder': pageOrder,
    'createdAt': createdAt,
    'updatedAt': updatedAt,
    'rev': rev,
    'tags': tags,
    if (favorite) 'favorite': true,
    if (trashedAt != null) 'trashedAt': trashedAt,
    if (sortIndex != null) 'sortIndex': sortIndex,
    if (defaultTemplate != null || defaultSize != null)
      'defaultPaper': {
        if (defaultTemplate != null) 'template': defaultTemplate,
        if (defaultSize != null) 'size': defaultSize!.toJson(),
      },
  };

  factory Notebook.fromJson(Map<String, dynamic> j) {
    if (j['id'] is! String) throw const FormatException('Invalid notebook');
    final dp = j['defaultPaper'];
    return Notebook(
      id: j['id'] as String,
      title: j['title'] is String ? j['title'] as String : '',
      subject: j['subject'] is String ? j['subject'] as String : '',
      cover: j['cover'] is String ? j['cover'] as String : null,
      pageOrder: [for (final p in (j['pageOrder'] as List?) ?? const []) if (p is String) p],
      createdAt: isoTime(j['createdAt']),
      updatedAt: isoTime(j['updatedAt']),
      rev: (j['rev'] as num?)?.toInt() ?? 0,
      tags: [for (final t in (j['tags'] as List?) ?? const []) if (t is String) t],
      favorite: j['favorite'] == true,
      trashedAt: j['trashedAt'] as String?,
      sortIndex: (j['sortIndex'] as num?)?.toDouble(),
      defaultTemplate: dp is Map && dp['template'] is String ? dp['template'] as String : null,
      defaultSize: dp is Map && dp['size'] is Map ? PaperSize.fromJson(dp['size']) : null,
      extra: {
        for (final e in j.entries)
          if (!_known.contains(e.key)) e.key: e.value,
      },
    );
  }

  Notebook copy() => Notebook.fromJson(toJson());

  /// Fields the server does not store yet (it keeps only the contract
  /// fields); they stay on this device and survive server pulls.
  static const deviceLocalFields = {'favorite', 'trashedAt', 'sortIndex', 'defaultPaper'};

  /// Body for `PUT /api/notes/notebooks/:id`: the server requires
  /// `createdAt` as epoch milliseconds and sets `updatedAt` itself.
  Map<String, dynamic> toWireJson() {
    final j = toJson()..remove('updatedAt');
    final ms = epochMs(createdAt);
    if (ms == null) {
      j.remove('createdAt');
    } else {
      j['createdAt'] = ms;
    }
    return j;
  }

  /// [server] with the device-local fields of [local] carried over.
  static Notebook withLocalFields(Notebook server, Notebook? local) {
    if (local == null) return server;
    final j = server.toJson();
    final l = local.toJson();
    for (final k in deviceLocalFields) {
      if (!j.containsKey(k) && l.containsKey(k)) j[k] = l[k];
    }
    return Notebook.fromJson(j);
  }
}

/// Layout data for a page, kept in the database so the editor can lay out a
/// long notebook without decoding every page.
class PageMeta {
  const PageMeta({
    required this.id,
    required this.notebookId,
    required this.width,
    this.height,
    required this.contentHeight,
    this.template = 'blank',
    this.background = 'none',
    this.updatedAt = '',
  });

  final String id, notebookId;
  final double width;

  /// null = infinite page.
  final double? height;

  /// Rendered height (infinite pages grow with their content).
  final double contentHeight;
  final String template;
  final String background;
  final String updatedAt;

  factory PageMeta.of(InkPage p) => PageMeta(
    id: p.id,
    notebookId: p.notebookId,
    width: p.paper.size.w,
    height: p.paper.size.h,
    contentHeight: p.heightFor(),
    template: p.template,
    background: p.background.type,
    updatedAt: p.updatedAt,
  );
}
