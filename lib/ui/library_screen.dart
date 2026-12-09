// Library: notebooks by subject (dividers), grid or list, favourites,
// search across titles, tags, handwriting and PDF text, trash with restore,
// multi-select and manual ordering.
import 'dart:async';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../app_services.dart';
import '../data/library.dart';
import '../data/notebook.dart';
import '../ink/model.dart';
import '../l10n/l10n.dart';
import '../pdf/pdf_engine.dart';
import '../theme.dart';
import 'settings_screen.dart';
import 'sheets.dart';
import 'state_views.dart';
import 'sync_status.dart';
import 'thumbnails.dart';

enum LibraryFilter { all, favourites, subject, trash }

class LibraryScreen extends StatefulWidget {
  const LibraryScreen({super.key, required this.onOpen, this.selectedId, this.embedded = false});

  /// Opens a notebook (push on phones, right pane on tablets).
  final void Function(Notebook nb) onOpen;
  final String? selectedId;

  /// True when shown as the left pane of the split view.
  final bool embedded;

  @override
  State<LibraryScreen> createState() => LibraryScreenState();
}

class LibraryScreenState extends State<LibraryScreen> {
  List<Notebook>? _all;
  List<String> _subjects = [];
  Object? _error;
  LibraryFilter _filter = LibraryFilter.all;
  String? _subject;
  final Set<String> _selected = {};
  bool _searching = false;
  final _search = TextEditingController();
  Map<String, String>? _results;
  Timer? _searchTimer;
  StreamSubscription<String>? _sub;
  AppServices? _sv;
  AppServices get sv => _sv ??= context.services;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_sub == null) {
      _sub = sv.store.changes.listen((e) {
        if (e == 'notebooks') reload();
      });
      sv.settings.addListener(_onSettings);
      reload();
    }
  }

  @override
  void dispose() {
    _sub?.cancel();
    _searchTimer?.cancel();
    _search.dispose();
    sv.settings.removeListener(_onSettings);
    super.dispose();
  }

  void _onSettings() {
    if (mounted) setState(() {});
  }

  Future<void> reload() async {
    try {
      final all = await sv.store.notebooks();
      final subjects = await sv.library.subjects();
      if (!mounted) return;
      setState(() {
        _all = all;
        _subjects = subjects;
        _error = null;
      });
      if (_results != null) _runSearch(_search.text);
    } catch (e) {
      if (mounted) setState(() => _error = e);
    }
  }

  List<Notebook> get _visible {
    final all = _all ?? const <Notebook>[];
    Iterable<Notebook> list;
    switch (_filter) {
      case LibraryFilter.trash:
        list = all.where((n) => n.trashed);
      case LibraryFilter.favourites:
        list = all.where((n) => !n.trashed && n.favorite);
      case LibraryFilter.subject:
        list = all.where((n) => !n.trashed && n.subject == _subject);
      case LibraryFilter.all:
        list = all.where((n) => !n.trashed);
    }
    if (_results != null) list = list.where((n) => _results!.containsKey(n.id));
    final out = list.toList();
    switch (sv.settings.librarySort) {
      case 'title':
        out.sort((a, b) => a.title.toLowerCase().compareTo(b.title.toLowerCase()));
      case 'created':
        out.sort((a, b) => b.createdAt.compareTo(a.createdAt));
      case 'updated':
        out.sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
      default:
        out.sort((a, b) {
          final x = a.sortIndex ?? double.infinity, y = b.sortIndex ?? double.infinity;
          final c = x.compareTo(y);
          return c != 0 ? c : b.updatedAt.compareTo(a.updatedAt);
        });
    }
    return out;
  }

  void _runSearch(String q) {
    _searchTimer?.cancel();
    _searchTimer = Timer(const Duration(milliseconds: 220), () async {
      if (q.trim().isEmpty) {
        if (mounted) setState(() => _results = null);
        return;
      }
      final r = await sv.store.search(q);
      if (mounted) setState(() => _results = r);
    });
  }

  // ---------------------------------------------------------------- actions
  Future<void> newNotebook() async {
    final s = context.s;
    final r = await showNewNotebookSheet(
      context,
      subjects: _subjects,
      subject: _filter == LibraryFilter.subject ? _subject : null,
      defaultTemplate: sv.settings.defaultTemplate,
      defaultSize: sv.settings.defaultSize,
    );
    if (r == null || !mounted) return;
    final nb = await sv.library.createNotebook(title: r.title, subject: r.subject, cover: r.cover, template: r.template, size: r.size, paperColor: r.paperColor);
    if (sv.settings.haptics) HapticFeedback.lightImpact();
    widget.onOpen(nb);
    if (mounted) showMessage(context, s.tr('notebook_created'));
  }

  Future<void> pickAndImportPdf() async {
    final s = context.s;
    try {
      final res = await FilePicker.pickFiles(type: FileType.custom, allowedExtensions: ['pdf']);
      final file = res.firstOrNull;
      if (file == null || !mounted) return;
      final bytes = await file.readAsBytes();
      if (!mounted) return;
      showMessage(context, s.tr('importing'));
      final title = file.name.replaceAll(RegExp(r'\.pdf$', caseSensitive: false), '');
      final r = await importPdf(library: sv.library, store: sv.store, engine: sv.pdf, bytes: bytes, title: title);
      if (!mounted) return;
      widget.onOpen(r.notebook);
      showMessage(context, r.textFound ? s.tr('import_done_text', {'count': r.pageIds.length}) : s.tr('import_done', {'count': r.pageIds.length}));
    } catch (e) {
      if (mounted) showMessage(context, friendlyError(s, e));
    }
  }

  Future<void> _rename(Notebook nb) async {
    final s = context.s;
    final t = await promptText(context, title: s.tr('rename'), initial: nb.title, action: s.tr('save'), cancel: s.tr('cancel'));
    if (t == null || t.isEmpty) return;
    await sv.library.rename(nb, t);
  }

  Future<void> _setSubject(List<Notebook> nbs) async {
    final s = context.s;
    final choice = await showModalBottomSheet<String>(
      context: context,
      builder: (ctx) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            ListTile(leading: const Icon(Icons.layers_clear_outlined), title: Text(s.tr('no_subject')), onTap: () => Navigator.pop(ctx, '')),
            for (final sub in _subjects) ListTile(leading: const Icon(Icons.folder_outlined), title: Text(sub), onTap: () => Navigator.pop(ctx, sub)),
            ListTile(leading: const Icon(Icons.create_new_folder_outlined), title: Text(s.tr('new_subject')), onTap: () => Navigator.pop(ctx, '\u0000new')),
          ],
        ),
      ),
    );
    if (choice == null || !mounted) return;
    var subject = choice;
    if (choice == '\u0000new') {
      final name = await promptText(context, title: s.tr('new_subject'), action: s.tr('create'), cancel: s.tr('cancel'));
      if (name == null || name.isEmpty) return;
      await sv.library.addSubject(name);
      subject = name;
    }
    for (final nb in nbs) {
      nb.subject = subject;
      await sv.store.saveNotebook(nb);
    }
  }

  Future<void> _editTags(Notebook nb) async {
    final s = context.s;
    final t = await promptText(context, title: s.tr('tags'), initial: nb.tags.join(', '), hint: s.tr('tags_hint'), action: s.tr('save'), cancel: s.tr('cancel'));
    if (t == null) return;
    nb.tags = [for (final x in t.split(',')) if (x.trim().isNotEmpty) x.trim()];
    await sv.store.saveNotebook(nb);
  }

  Future<void> _cover(Notebook nb) async {
    final s = context.s;
    final c = await showModalBottomSheet<String>(
      context: context,
      builder: (ctx) => Padding(
        padding: const EdgeInsets.fromLTRB(Space.xl, 0, Space.xl, Space.xl),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(s.tr('cover'), style: Theme.of(ctx).textTheme.titleLarge),
            const SizedBox(height: Space.md),
            ColorDots(colors: coverColors, selected: nb.cover, onSelect: (v) => Navigator.pop(ctx, v), labelKey: 'cover'),
          ],
        ),
      ),
    );
    if (c == null) return;
    nb.cover = c;
    await sv.store.saveNotebook(nb);
  }

  Future<void> _toggleFavourite(List<Notebook> nbs) async {
    final on = !nbs.every((n) => n.favorite);
    for (final nb in nbs) {
      nb.favorite = on;
      await sv.store.saveNotebook(nb);
    }
  }

  Future<void> _trash(List<Notebook> nbs) async {
    final s = context.s;
    for (final nb in nbs) {
      await sv.library.trash(nb);
    }
    if (!mounted) return;
    showMessage(context, s.tr('moved_to_trash', {'count': nbs.length}), actionLabel: s.tr('undo'), onAction: () async {
      for (final nb in nbs) {
        await sv.library.restore(nb);
      }
    });
  }

  Future<void> _restore(List<Notebook> nbs) async {
    for (final nb in nbs) {
      await sv.library.restore(nb);
    }
  }

  Future<void> _deleteForever(List<Notebook> nbs) async {
    final s = context.s;
    final ok = await confirm(context, title: s.tr('delete_forever_q', {'count': nbs.length}), message: s.tr('delete_forever_msg'), action: s.tr('delete_forever'), cancel: s.tr('cancel'), destructive: true);
    if (!ok) return;
    for (final nb in nbs) {
      await sv.store.deleteNotebook(nb.id);
    }
  }

  Future<void> _emptyTrash() async {
    final s = context.s;
    final ok = await confirm(context, title: s.tr('empty_trash_q'), message: s.tr('delete_forever_msg'), action: s.tr('empty_trash'), cancel: s.tr('cancel'), destructive: true);
    if (ok) await sv.library.emptyTrash();
  }

  Future<void> _duplicate(Notebook nb) async {
    await sv.library.duplicateNotebook(nb, titleSuffix: context.s.tr('copy_suffix'));
  }

  void _toggleSelect(Notebook nb) {
    tapHaptic();
    setState(() {
      if (!_selected.remove(nb.id)) _selected.add(nb.id);
    });
  }

  List<Notebook> get _selectedNotebooks => [for (final n in _all ?? const <Notebook>[]) if (_selected.contains(n.id)) n];

  Future<void> _manageSubject(String sub) async {
    final s = context.s;
    final action = await showModalBottomSheet<String>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ListTile(leading: const Icon(Icons.edit_outlined), title: Text(s.tr('rename')), onTap: () => Navigator.pop(ctx, 'rename')),
          ListTile(leading: const Icon(Icons.delete_outline_rounded), title: Text(s.tr('delete_subject')), onTap: () => Navigator.pop(ctx, 'delete')),
        ]),
      ),
    );
    if (!mounted) return;
    if (action == 'rename') {
      final name = await promptText(context, title: s.tr('rename'), initial: sub, action: s.tr('save'), cancel: s.tr('cancel'));
      if (name != null && name.isNotEmpty) {
        await sv.library.renameSubject(sub, name);
        setState(() => _subject = name);
      }
    } else if (action == 'delete') {
      final ok = await confirm(context, title: s.tr('delete_subject_q'), message: s.tr('delete_subject_msg'), action: s.tr('delete'), cancel: s.tr('cancel'));
      if (ok) {
        await sv.library.deleteSubject(sub);
        setState(() => _filter = LibraryFilter.all);
      }
    }
    reload();
  }

  // ------------------------------------------------------------------- UI
  @override
  Widget build(BuildContext context) {
    final s = context.s;
    final selecting = _selected.isNotEmpty;
    final trash = _filter == LibraryFilter.trash;
    return PopScope(
      canPop: !selecting && !_searching,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        setState(() {
          _selected.clear();
          if (_searching) {
            _searching = false;
            _search.clear();
            _results = null;
          }
        });
      },
      child: Scaffold(
        appBar: selecting ? _selectionBar(s, trash) : _mainBar(s, trash),
        floatingActionButton: trash || selecting
            ? null
            : FloatingActionButton.extended(
                heroTag: 'new-notebook',
                onPressed: _showCreateMenu,
                icon: const Icon(Icons.add_rounded),
                label: Text(s.tr('new')),
              ),
        body: Column(
          children: [
            _filters(s),
            Expanded(child: _body(s)),
          ],
        ),
      ),
    );
  }

  Future<void> _showCreateMenu() async {
    final s = context.s;
    final v = await showModalBottomSheet<String>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ListTile(leading: const Icon(Icons.menu_book_rounded), title: Text(s.tr('new_notebook')), subtitle: Text(s.tr('new_notebook_hint')), onTap: () => Navigator.pop(ctx, 'nb')),
          ListTile(leading: const Icon(Icons.picture_as_pdf_outlined), title: Text(s.tr('import_pdf')), subtitle: Text(s.tr('import_pdf_hint')), onTap: () => Navigator.pop(ctx, 'pdf')),
          ListTile(leading: const Icon(Icons.create_new_folder_outlined), title: Text(s.tr('new_subject')), onTap: () => Navigator.pop(ctx, 'subject')),
        ]),
      ),
    );
    if (!mounted) return;
    switch (v) {
      case 'nb':
        await newNotebook();
      case 'pdf':
        await pickAndImportPdf();
      case 'subject':
        final name = await promptText(context, title: s.tr('new_subject'), action: s.tr('create'), cancel: s.tr('cancel'));
        if (name != null && name.isNotEmpty) {
          await sv.library.addSubject(name);
          await reload();
          setState(() {
            _filter = LibraryFilter.subject;
            _subject = name;
          });
        }
    }
  }

  PreferredSizeWidget _mainBar(dynamic s, bool trash) {
    if (_searching) {
      return AppBar(
        leading: IconButton(
          tooltip: s.tr('close_search'),
          icon: const Icon(Icons.arrow_back_rounded),
          onPressed: () => setState(() {
            _searching = false;
            _search.clear();
            _results = null;
          }),
        ),
        title: TextField(
          controller: _search,
          autofocus: true,
          textInputAction: TextInputAction.search,
          decoration: InputDecoration(hintText: s.tr('search_hint'), border: InputBorder.none, filled: false),
          onChanged: _runSearch,
        ),
        actions: [
          if (_search.text.isNotEmpty)
            IconButton(
              tooltip: s.tr('clear'),
              icon: const Icon(Icons.close_rounded),
              onPressed: () {
                _search.clear();
                _runSearch('');
              },
            ),
        ],
      );
    }
    return AppBar(
      title: Text(trash ? s.tr('trash') : s.tr('library_title')),
      actions: [
        if (!trash) IconButton(tooltip: s.tr('search'), icon: const Icon(Icons.search_rounded), onPressed: () => setState(() => _searching = true)),
        const SyncStatusButton(),
        if (trash && (_all ?? []).any((n) => n.trashed))
          TextButton(onPressed: _emptyTrash, child: Text(s.tr('empty_trash')))
        else
          PopupMenuButton<String>(
            tooltip: s.tr('more'),
            onSelected: (v) {
              switch (v) {
                case 'grid':
                  sv.settings.update((x) => x.libraryGrid = !x.libraryGrid);
                case 'settings':
                  Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const SettingsScreen()));
                default:
                  if (v.startsWith('sort:')) sv.settings.update((x) => x.librarySort = v.substring(5));
              }
            },
            itemBuilder: (_) => [
              PopupMenuItem(
                value: 'grid',
                child: ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(sv.settings.libraryGrid ? Icons.view_list_rounded : Icons.grid_view_rounded),
                  title: Text(sv.settings.libraryGrid ? s.tr('view_list') : s.tr('view_grid')),
                ),
              ),
              const PopupMenuDivider(),
              for (final k in const ['manual', 'updated', 'title', 'created'])
                CheckedPopupMenuItem(value: 'sort:$k', checked: sv.settings.librarySort == k, child: Text(s.tr('sort_$k'))),
              const PopupMenuDivider(),
              PopupMenuItem(value: 'settings', child: ListTile(contentPadding: EdgeInsets.zero, leading: const Icon(Icons.settings_outlined), title: Text(s.tr('settings')))),
            ],
          ),
      ],
    );
  }

  PreferredSizeWidget _selectionBar(dynamic s, bool trash) {
    final nbs = _selectedNotebooks;
    return AppBar(
      leading: IconButton(tooltip: s.tr('cancel'), icon: const Icon(Icons.close_rounded), onPressed: () => setState(_selected.clear)),
      title: Text(s.tr('selected_count', {'count': _selected.length})),
      actions: trash
          ? [
              IconButton(tooltip: s.tr('restore'), icon: const Icon(Icons.restore_from_trash_rounded), onPressed: () async {
                await _restore(nbs);
                setState(_selected.clear);
              }),
              IconButton(tooltip: s.tr('delete_forever'), icon: const Icon(Icons.delete_forever_rounded), onPressed: () async {
                await _deleteForever(nbs);
                setState(_selected.clear);
              }),
            ]
          : [
              IconButton(
                tooltip: s.tr('select_all'),
                icon: const Icon(Icons.select_all_rounded),
                onPressed: () => setState(() => _selected.addAll(_visible.map((n) => n.id))),
              ),
              IconButton(tooltip: s.tr('favourite'), icon: Icon(nbs.every((n) => n.favorite) ? Icons.star_rounded : Icons.star_border_rounded), onPressed: () => _toggleFavourite(nbs)),
              IconButton(tooltip: s.tr('move_to_subject'), icon: const Icon(Icons.drive_file_move_outline), onPressed: () async {
                await _setSubject(nbs);
                setState(_selected.clear);
              }),
              IconButton(tooltip: s.tr('move_to_trash'), icon: const Icon(Icons.delete_outline_rounded), onPressed: () async {
                await _trash(nbs);
                setState(_selected.clear);
              }),
            ],
    );
  }

  Widget _filters(dynamic s) {
    final chips = <Widget>[
      _chip(s.tr('all_notes'), Icons.auto_stories_outlined, _filter == LibraryFilter.all, () => setState(() => _filter = LibraryFilter.all)),
      _chip(s.tr('favourites'), Icons.star_border_rounded, _filter == LibraryFilter.favourites, () => setState(() => _filter = LibraryFilter.favourites)),
      for (final sub in _subjects)
        GestureDetector(
          onLongPress: () => _manageSubject(sub),
          child: _chip(sub, Icons.folder_outlined, _filter == LibraryFilter.subject && _subject == sub, () => setState(() {
            _filter = LibraryFilter.subject;
            _subject = sub;
          })),
        ),
      _chip(s.tr('trash'), Icons.delete_outline_rounded, _filter == LibraryFilter.trash, () => setState(() {
        _filter = LibraryFilter.trash;
        _selected.clear();
      })),
    ];
    return SizedBox(
      height: 56,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: Space.lg, vertical: Space.sm),
        itemCount: chips.length,
        separatorBuilder: (_, _) => const SizedBox(width: Space.sm),
        itemBuilder: (_, i) => chips[i],
      ),
    );
  }

  Widget _chip(String label, IconData icon, bool selected, VoidCallback onTap) => FilterChip(
    avatar: Icon(icon, size: 18),
    label: Text(label),
    selected: selected,
    showCheckmark: false,
    onSelected: (_) {
      tapHaptic();
      onTap();
    },
  );

  Widget _body(dynamic s) {
    if (_error != null) return StatusView.error(strings: s, onRetry: reload);
    if (_all == null) return const SkeletonGrid();
    final list = _visible;
    if (list.isEmpty) {
      if (_results != null) {
        return StatusView(icon: Icons.search_off_rounded, title: s.tr('no_results'), message: s.tr('no_results_hint'));
      }
      return switch (_filter) {
        LibraryFilter.trash => StatusView(icon: Icons.delete_outline_rounded, title: s.tr('trash_empty'), message: s.tr('trash_empty_hint')),
        LibraryFilter.favourites => StatusView(icon: Icons.star_border_rounded, title: s.tr('no_favourites'), message: s.tr('no_favourites_hint')),
        _ => StatusView(
          icon: Icons.edit_note_rounded,
          title: s.tr('empty_library'),
          message: s.tr('empty_library_hint'),
          actionLabel: s.tr('new_notebook'),
          actionIcon: Icons.add_rounded,
          onAction: newNotebook,
        ),
      };
    }
    final refresh = sv.account.signedIn ? () => sv.sync.syncNow() : () async {};
    final manual = sv.settings.librarySort == 'manual' && _results == null && _filter != LibraryFilter.trash;
    if (!sv.settings.libraryGrid) {
      if (manual && _selected.isEmpty) {
        return RefreshIndicator(
          onRefresh: refresh,
          child: ReorderableListView.builder(
            padding: const EdgeInsets.only(bottom: 96),
            itemCount: list.length,
            onReorderItem: (from, to) async {
              final order = List.of(list);
              final item = order.removeAt(from);
              order.insert(to, item);
              await sv.library.reorder(order);
            },
            itemBuilder: (_, i) => _listTile(list[i], s, key: ValueKey(list[i].id), reorderIndex: i),
          ),
        );
      }
      return RefreshIndicator(
        onRefresh: refresh,
        child: ListView.builder(
          padding: const EdgeInsets.only(bottom: 96),
          itemCount: list.length,
          itemBuilder: (_, i) => _listTile(list[i], s),
        ),
      );
    }
    return RefreshIndicator(
      onRefresh: refresh,
      child: GridView.builder(
        padding: const EdgeInsets.fromLTRB(Space.lg, Space.sm, Space.lg, 96),
        gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
          maxCrossAxisExtent: 190,
          childAspectRatio: 0.62,
          crossAxisSpacing: Space.lg,
          mainAxisSpacing: Space.lg,
        ),
        itemCount: list.length,
        itemBuilder: (_, i) => _NotebookCard(
          nb: list[i],
          snippet: _results?[list[i].id],
          selected: _selected.contains(list[i].id),
          active: widget.selectedId == list[i].id,
          selecting: _selected.isNotEmpty,
          onTap: () => _selected.isNotEmpty ? _toggleSelect(list[i]) : (list[i].trashed ? _toggleSelect(list[i]) : widget.onOpen(list[i])),
          onLongPress: () => _toggleSelect(list[i]),
          menu: _menuFor(list[i], s),
        ),
      ),
    );
  }

  Widget _listTile(Notebook nb, dynamic s, {Key? key, int? reorderIndex}) {
    final selected = _selected.contains(nb.id);
    final snippet = _results?[nb.id];
    return ListTile(
      key: key,
      selected: selected || widget.selectedId == nb.id,
      leading: _Cover(nb: nb, width: 40, height: 52),
      title: Text(nb.title.isEmpty ? s.tr('untitled') : nb.title, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: Text(
        snippet != null && snippet != nb.title ? snippet : _subtitle(nb, s),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (nb.favorite) Icon(Icons.star_rounded, color: Theme.of(context).colorScheme.primary, size: 20),
          if (selected) const Icon(Icons.check_circle_rounded) else _menuFor(nb, s),
          if (reorderIndex != null) ReorderableDragStartListener(index: reorderIndex, child: const Padding(padding: EdgeInsets.all(12), child: Icon(Icons.drag_handle_rounded))),
        ],
      ),
      onTap: () => _selected.isNotEmpty || nb.trashed ? _toggleSelect(nb) : widget.onOpen(nb),
      onLongPress: () => _toggleSelect(nb),
    );
  }

  String _subtitle(Notebook nb, dynamic s) {
    final parts = <String>[
      s.tr('pages_count', {'count': nb.pageOrder.length}),
      _relative(nb.updatedAt, s),
      if (nb.subject.isNotEmpty) nb.subject,
      ...nb.tags.map((t) => '#$t'),
    ];
    return parts.join(' · ');
  }

  Widget _menuFor(Notebook nb, dynamic s) => PopupMenuButton<String>(
    tooltip: s.tr('more'),
    icon: const Icon(Icons.more_vert_rounded),
    onSelected: (v) {
      switch (v) {
        case 'open':
          widget.onOpen(nb);
        case 'rename':
          _rename(nb);
        case 'cover':
          _cover(nb);
        case 'subject':
          _setSubject([nb]);
        case 'tags':
          _editTags(nb);
        case 'fav':
          _toggleFavourite([nb]);
        case 'dup':
          _duplicate(nb);
        case 'trash':
          _trash([nb]);
        case 'restore':
          _restore([nb]);
        case 'delete':
          _deleteForever([nb]);
      }
    },
    itemBuilder: (_) => nb.trashed
        ? [
            PopupMenuItem(value: 'restore', child: Text(s.tr('restore'))),
            PopupMenuItem(value: 'delete', child: Text(s.tr('delete_forever'))),
          ]
        : [
            PopupMenuItem(value: 'open', child: Text(s.tr('open'))),
            PopupMenuItem(value: 'rename', child: Text(s.tr('rename'))),
            PopupMenuItem(value: 'cover', child: Text(s.tr('cover'))),
            PopupMenuItem(value: 'subject', child: Text(s.tr('move_to_subject'))),
            PopupMenuItem(value: 'tags', child: Text(s.tr('tags'))),
            PopupMenuItem(value: 'fav', child: Text(nb.favorite ? s.tr('unfavourite') : s.tr('favourite'))),
            PopupMenuItem(value: 'dup', child: Text(s.tr('duplicate'))),
            PopupMenuItem(value: 'trash', child: Text(s.tr('move_to_trash'))),
          ],
  );
}

String _relative(String iso, dynamic s) {
  final t = DateTime.tryParse(iso)?.toLocal();
  if (t == null) return '';
  final d = DateTime.now().difference(t);
  if (d.inMinutes < 1) return s.tr('just_now');
  if (d.inHours < 1) return s.tr('minutes_ago', {'count': d.inMinutes});
  if (d.inDays < 1) return s.tr('hours_ago', {'count': d.inHours});
  if (d.inDays < 7) return s.tr('days_ago', {'count': d.inDays});
  return '${t.day}.${t.month}.${t.year}';
}

class _Cover extends StatelessWidget {
  const _Cover({required this.nb, required this.width, required this.height});
  final Notebook nb;
  final double width, height;
  @override
  Widget build(BuildContext context) {
    final color = parseHexColor(nb.cover?.startsWith('#') == true ? nb.cover! : '#5B6170');
    return Container(
      width: width,
      height: height,
      decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(Radii.xs)),
      clipBehavior: Clip.antiAlias,
      child: Row(children: [
        Container(width: width * 0.12, color: Colors.black.withValues(alpha: 0.18)),
        if (nb.pageOrder.isNotEmpty)
          Expanded(
            child: Padding(
              padding: EdgeInsets.all(width * 0.1),
              child: ClipRRect(borderRadius: BorderRadius.circular(2), child: PageThumbnail(pageId: nb.pageOrder.first, width: width, version: nb.updatedAt)),
            ),
          ),
      ]),
    );
  }
}

class _NotebookCard extends StatelessWidget {
  const _NotebookCard({
    required this.nb,
    required this.selected,
    required this.active,
    required this.selecting,
    required this.onTap,
    required this.onLongPress,
    required this.menu,
    this.snippet,
  });
  final Notebook nb;
  final bool selected, active, selecting;
  final VoidCallback onTap, onLongPress;
  final Widget menu;
  final String? snippet;

  @override
  Widget build(BuildContext context) {
    final s = context.s;
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final color = parseHexColor(nb.cover?.startsWith('#') == true ? nb.cover! : '#5B6170');
    return Semantics(
      button: true,
      selected: selected,
      label: nb.title.isEmpty ? s.tr('untitled') : nb.title,
      child: InkWell(
        onTap: onTap,
        onLongPress: onLongPress,
        borderRadius: BorderRadius.circular(Radii.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: AnimatedScale(
                scale: selected ? 0.94 : 1,
                duration: Motion.fast,
                child: Container(
                  decoration: BoxDecoration(
                    color: color,
                    borderRadius: const BorderRadius.only(
                      topLeft: Radius.circular(4),
                      bottomLeft: Radius.circular(4),
                      topRight: Radius.circular(Radii.md),
                      bottomRight: Radius.circular(Radii.md),
                    ),
                    border: Border.all(color: selected || active ? cs.primary : Colors.transparent, width: 3),
                    boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.12), blurRadius: 10, offset: const Offset(0, 4))],
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      Row(children: [
                        Container(width: 12, color: Colors.black.withValues(alpha: 0.18)),
                        Expanded(
                          child: Padding(
                            padding: const EdgeInsets.fromLTRB(10, 12, 12, 12),
                            child: nb.pageOrder.isEmpty
                                ? const SizedBox()
                                : ClipRRect(
                                    borderRadius: BorderRadius.circular(4),
                                    child: PageThumbnail(pageId: nb.pageOrder.first, width: 150, version: nb.updatedAt),
                                  ),
                          ),
                        ),
                      ]),
                      if (nb.favorite)
                        const Positioned(top: 6, right: 6, child: Icon(Icons.star_rounded, color: Color(0xFFF2B400), size: 22, shadows: [Shadow(blurRadius: 4)])),
                      if (selecting)
                        Positioned(
                          top: 6,
                          left: 18,
                          child: Icon(selected ? Icons.check_circle_rounded : Icons.radio_button_unchecked_rounded, color: Colors.white, shadows: const [Shadow(blurRadius: 6)]),
                        ),
                    ],
                  ),
                ),
              ),
            ),
            const SizedBox(height: Space.sm),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(nb.title.isEmpty ? s.tr('untitled') : nb.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: theme.textTheme.titleSmall),
                      Text(
                        snippet != null && snippet != nb.title ? snippet! : '${s.tr('pages_count', {'count': nb.pageOrder.length})} · ${_relative(nb.updatedAt, s)}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodySmall?.copyWith(color: cs.onSurfaceVariant),
                      ),
                    ],
                  ),
                ),
                SizedBox(width: 36, height: 40, child: selecting ? null : menu),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
