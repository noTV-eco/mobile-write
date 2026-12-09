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
import '../l10n/app_strings.dart';
import '../l10n/l10n.dart';
import '../pdf/pdf_engine.dart';
import '../theme.dart';
import 'paper.dart';
import 'settings_screen.dart';
import 'sheets.dart';
import 'state_views.dart';
import 'sync_status.dart';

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
            SheetTitle(s.tr('move_to_subject')),
            SheetAction(icon: Icons.layers_clear_outlined, color: Theme.of(ctx).colorScheme.outline, title: s.tr('no_subject'), onTap: () => Navigator.pop(ctx, '')),
            for (final sub in _subjects) SheetAction(icon: Icons.folder_outlined, color: subjectColor(sub), title: sub, onTap: () => Navigator.pop(ctx, sub)),
            SheetAction(icon: Icons.create_new_folder_outlined, title: s.tr('new_subject'), onTap: () => Navigator.pop(ctx, '\u0000new')),
            const SizedBox(height: Space.md),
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
            SheetTitle(s.tr('cover'), padding: const EdgeInsets.only(bottom: Space.md)),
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
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          SheetTitle(sub),
          SheetAction(icon: Icons.edit_outlined, color: subjectColor(sub), title: s.tr('rename'), onTap: () => Navigator.pop(ctx, 'rename')),
          SheetAction(icon: Icons.delete_outline_rounded, color: Theme.of(ctx).colorScheme.error, title: s.tr('delete_subject'), onTap: () => Navigator.pop(ctx, 'delete')),
          const SizedBox(height: Space.md),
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
  /// When the current view (filter, layout, search) first appeared; cards
  /// only play their entrance in the first moments after that.
  DateTime _viewSince = DateTime.now();
  String? _viewKey;

  String get _currentViewKey =>
      '${_filter.name}|$_subject|${sv.settings.libraryGrid}|${_all == null}|${_error != null}|${_results != null}';

  bool get _animateEntrance => DateTime.now().difference(_viewSince) < const Duration(milliseconds: 600);

  @override
  Widget build(BuildContext context) {
    final s = context.s;
    final cs = Theme.of(context).colorScheme;
    final selecting = _selected.isNotEmpty;
    final trash = _filter == LibraryFilter.trash;
    final key = _currentViewKey;
    if (key != _viewKey) {
      _viewKey = key;
      _viewSince = DateTime.now();
    }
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
        appBar: selecting ? _selectionBar(s, trash) : null,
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
            if (!selecting) SafeArea(bottom: false, child: _header(s, trash)) else const SizedBox(height: Space.sm),
            _filters(s),
            Expanded(
              child: Material(
                color: cs.surface,
                child: AnimatedSwitcher(
                  duration: Motion.medium,
                  switchInCurve: Motion.curve,
                  switchOutCurve: Curves.easeIn,
                  child: KeyedSubtree(key: ValueKey(key), child: _body(s)),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _showCreateMenu() async {
    final s = context.s;
    final cs = Theme.of(context).colorScheme;
    final v = await showModalBottomSheet<String>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          SheetTitle(s.tr('create')),
          SheetAction(icon: Icons.menu_book_rounded, title: s.tr('new_notebook'), subtitle: s.tr('new_notebook_hint'), onTap: () => Navigator.pop(ctx, 'nb')),
          SheetAction(
            icon: Icons.picture_as_pdf_outlined,
            color: cs.error,
            title: s.tr('import_pdf'),
            subtitle: s.tr('import_pdf_hint'),
            onTap: () => Navigator.pop(ctx, 'pdf'),
          ),
          SheetAction(icon: Icons.create_new_folder_outlined, color: cs.secondary, title: s.tr('new_subject'), onTap: () => Navigator.pop(ctx, 'subject')),
          const SizedBox(height: Space.md),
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

  void _closeSearch() => setState(() {
    _searching = false;
    _search.clear();
    _results = null;
  });

  Widget _header(AppStrings s, bool trash) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final compact = MediaQuery.sizeOf(context).height < 520;
    if (_searching) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(Space.xs, Space.sm, Space.sm, Space.md),
        child: Row(children: [
          IconButton(tooltip: s.tr('close_search'), icon: const Icon(Icons.arrow_back_rounded), onPressed: _closeSearch),
          Expanded(
            child: TextField(
              controller: _search,
              autofocus: true,
              textInputAction: TextInputAction.search,
              style: theme.textTheme.bodyLarge,
              decoration: InputDecoration(
                hintText: s.tr('search_hint'),
                prefixIcon: const Icon(Icons.search_rounded),
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(Radii.md), borderSide: BorderSide.none),
                enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(Radii.md), borderSide: BorderSide.none),
                focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(Radii.md), borderSide: BorderSide(color: cs.primary, width: 1.5)),
                suffixIcon: _search.text.isEmpty
                    ? null
                    : IconButton(
                        tooltip: s.tr('clear'),
                        icon: const Icon(Icons.close_rounded),
                        onPressed: () {
                          _search.clear();
                          _runSearch('');
                          setState(() {});
                        },
                      ),
              ),
              onChanged: (v) {
                _runSearch(v);
                setState(() {});
              },
            ),
          ),
        ]),
      );
    }
    final hasTrash = (_all ?? const <Notebook>[]).any((n) => n.trashed);
    final title = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (!compact)
          Text(s.tr('title').toUpperCase(), style: theme.textTheme.labelSmall?.copyWith(color: cs.primary, letterSpacing: 2.2)),
        Semantics(
          header: true,
          child: Text(
            trash ? s.tr('trash') : s.tr('library_title'),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: compact ? theme.textTheme.headlineSmall : theme.textTheme.headlineMedium,
          ),
        ),
      ],
    );
    return Padding(
      padding: EdgeInsets.fromLTRB(Space.xl, compact ? Space.xs : Space.md, Space.sm, compact ? Space.xs : Space.md),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Expanded(child: title),
          if (!trash && compact) IconButton(tooltip: s.tr('search'), icon: const Icon(Icons.search_rounded), onPressed: () => setState(() => _searching = true)),
          const SyncStatusButton(),
          if (trash && hasTrash)
            TextButton(
              style: TextButton.styleFrom(foregroundColor: cs.error),
              onPressed: _emptyTrash,
              child: Text(s.tr('empty_trash')),
            )
          else if (!trash)
            _overflowMenu(s),
        ]),
        if (!trash && !compact) ...[
          const SizedBox(height: Space.md),
          Padding(
            padding: const EdgeInsets.only(right: Space.md),
            child: Semantics(
              button: true,
              label: s.tr('search'),
              excludeSemantics: true,
              child: Material(
                color: cs.surfaceContainer,
                borderRadius: BorderRadius.circular(Radii.md),
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  onTap: () => setState(() => _searching = true),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(minHeight: NoemtTheme.minTap),
                    child: Row(children: [
                      const SizedBox(width: Space.md + 2),
                      Icon(Icons.search_rounded, color: cs.onSurfaceVariant),
                      const SizedBox(width: Space.md),
                      Expanded(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: Space.sm),
                          child: Text(
                            s.tr('search_hint'),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.bodyLarge?.copyWith(color: cs.onSurfaceVariant),
                          ),
                        ),
                      ),
                      const SizedBox(width: Space.md),
                    ]),
                  ),
                ),
              ),
            ),
          ),
        ],
      ]),
    );
  }

  Widget _overflowMenu(AppStrings s) => PopupMenuButton<String>(
    tooltip: s.tr('more'),
    icon: const Icon(Icons.more_vert_rounded),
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
          leading: Icon(sv.settings.libraryGrid ? Icons.view_agenda_outlined : Icons.grid_view_rounded),
          title: Text(sv.settings.libraryGrid ? s.tr('view_list') : s.tr('view_grid')),
        ),
      ),
      const PopupMenuDivider(),
      for (final k in const ['manual', 'updated', 'title', 'created'])
        CheckedPopupMenuItem(value: 'sort:$k', checked: sv.settings.librarySort == k, child: Text(s.tr('sort_$k'))),
      const PopupMenuDivider(),
      PopupMenuItem(value: 'settings', child: ListTile(contentPadding: EdgeInsets.zero, leading: const Icon(Icons.settings_outlined), title: Text(s.tr('settings')))),
    ],
  );

  PreferredSizeWidget _selectionBar(AppStrings s, bool trash) {
    final nbs = _selectedNotebooks;
    final cs = Theme.of(context).colorScheme;
    return AppBar(
      backgroundColor: cs.primaryContainer,
      foregroundColor: cs.onPrimaryContainer,
      iconTheme: IconThemeData(color: cs.onPrimaryContainer),
      actionsIconTheme: IconThemeData(color: cs.onPrimaryContainer),
      leading: IconButton(tooltip: s.tr('cancel'), icon: const Icon(Icons.close_rounded), onPressed: () => setState(_selected.clear)),
      title: AnimatedSwitcher(
        duration: Motion.fast,
        child: Text(s.tr('selected_count', {'count': _selected.length}), key: ValueKey(_selected.length)),
      ),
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
              IconButton(
                tooltip: s.tr('favourite'),
                icon: Icon(nbs.every((n) => n.favorite) ? Icons.bookmark_rounded : Icons.bookmark_border_rounded),
                onPressed: () => _toggleFavourite(nbs),
              ),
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

  Widget _filters(AppStrings s) {
    final cs = Theme.of(context).colorScheme;
    final pal = context.palette;
    void pick(LibraryFilter f, [String? sub]) {
      tapHaptic();
      setState(() {
        _filter = f;
        _subject = sub;
        if (f == LibraryFilter.trash) _selected.clear();
      });
    }

    final tabs = <Widget>[
      IndexTab(
        label: s.tr('all_notes'),
        icon: Icons.auto_stories_outlined,
        selected: _filter == LibraryFilter.all,
        onTap: () => pick(LibraryFilter.all),
      ),
      IndexTab(
        label: s.tr('favourites'),
        icon: Icons.bookmark_border_rounded,
        color: pal.ochre,
        selected: _filter == LibraryFilter.favourites,
        onTap: () => pick(LibraryFilter.favourites),
      ),
      for (final sub in _subjects)
        IndexTab(
          label: sub,
          color: subjectColor(sub),
          selected: _filter == LibraryFilter.subject && _subject == sub,
          onTap: () => pick(LibraryFilter.subject, sub),
          onLongPress: () => _manageSubject(sub),
        ),
      IndexTab(
        label: s.tr('trash'),
        icon: Icons.delete_outline_rounded,
        color: cs.outline,
        selected: _filter == LibraryFilter.trash,
        onTap: () => pick(LibraryFilter.trash),
      ),
    ];
    return SizedBox(
      height: NoemtTheme.minTap + 4,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.only(left: Space.md, right: Space.lg, top: 4),
        children: tabs,
      ),
    );
  }

  Widget _body(AppStrings s) {
    if (_error != null) return StatusView.error(strings: s, onRetry: reload);
    if (_all == null) return const SkeletonGrid();
    final list = _visible;
    if (list.isEmpty) {
      if (_results != null) {
        return StatusView(icon: Icons.search_off_rounded, title: s.tr('no_results'), message: s.tr('no_results_hint'));
      }
      return switch (_filter) {
        LibraryFilter.trash => StatusView(icon: Icons.delete_outline_rounded, title: s.tr('trash_empty'), message: s.tr('trash_empty_hint')),
        LibraryFilter.favourites => StatusView(icon: Icons.bookmark_border_rounded, title: s.tr('no_favourites'), message: s.tr('no_favourites_hint')),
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
    final animate = _animateEntrance;
    Widget enter(int i, Widget child) => animate && i < 12 ? Entrance(index: i, child: child) : child;
    if (!sv.settings.libraryGrid) {
      if (manual && _selected.isEmpty) {
        return RefreshIndicator(
          onRefresh: refresh,
          child: ReorderableListView.builder(
            padding: const EdgeInsets.fromLTRB(Space.sm, Space.sm, Space.sm, 112),
            itemCount: list.length,
            proxyDecorator: (child, _, _) => Material(
              color: Theme.of(context).colorScheme.surface,
              elevation: 0,
              borderRadius: BorderRadius.circular(Radii.md),
              child: DecoratedBox(
                decoration: BoxDecoration(borderRadius: BorderRadius.circular(Radii.md), boxShadow: context.palette.lift(1.2)),
                child: child,
              ),
            ),
            onReorderItem: (from, to) async {
              final order = List.of(list);
              final item = order.removeAt(from);
              order.insert(to, item);
              await sv.library.reorder(order);
            },
            itemBuilder: (_, i) => KeyedSubtree(key: ValueKey(list[i].id), child: enter(i, _listTile(list[i], s, reorderIndex: i))),
          ),
        );
      }
      return RefreshIndicator(
        onRefresh: refresh,
        child: ListView.builder(
          padding: const EdgeInsets.fromLTRB(Space.sm, Space.sm, Space.sm, 112),
          itemCount: list.length,
          itemBuilder: (_, i) => enter(i, _listTile(list[i], s)),
        ),
      );
    }
    return RefreshIndicator(
      onRefresh: refresh,
      child: GridView.builder(
        padding: const EdgeInsets.fromLTRB(Space.lg + 2, Space.xl, Space.lg, 112),
        gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
          // Smaller covers when the screen is short (landscape phones).
          maxCrossAxisExtent: MediaQuery.sizeOf(context).height < 520 ? 136 : 184,
          childAspectRatio: 0.63,
          crossAxisSpacing: Space.lg + 4,
          mainAxisSpacing: Space.xl,
        ),
        itemCount: list.length,
        itemBuilder: (_, i) => enter(
          i,
          _NotebookCard(
            nb: list[i],
            snippet: _results?[list[i].id],
            selected: _selected.contains(list[i].id),
            active: widget.selectedId == list[i].id,
            selecting: _selected.isNotEmpty,
            hero: !widget.embedded,
            onTap: () => _selected.isNotEmpty ? _toggleSelect(list[i]) : (list[i].trashed ? _toggleSelect(list[i]) : widget.onOpen(list[i])),
            onLongPress: () => _toggleSelect(list[i]),
            menu: _menuFor(list[i], s),
          ),
        ),
      ),
    );
  }

  Widget _listTile(Notebook nb, AppStrings s, {int? reorderIndex}) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final selected = _selected.contains(nb.id);
    final snippet = _results?[nb.id];
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: ListTile(
        selected: selected || widget.selectedId == nb.id,
        contentPadding: const EdgeInsets.fromLTRB(Space.md, Space.xs, Space.xs, Space.xs),
        leading: SizedBox(
          width: 42,
          height: 56,
          child: NotebookCover(color: coverColorOf(nb.cover), compact: true, favorite: nb.favorite),
        ),
        title: Text(
          nb.title.isEmpty ? s.tr('untitled') : nb.title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: NoemtTheme.serif(theme.textTheme.titleMedium).copyWith(fontSize: 17, color: cs.onSurface),
        ),
        subtitle: Text(
          snippet != null && snippet != nb.title ? snippet : _subtitle(nb, s),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (selected)
              Padding(padding: const EdgeInsets.all(Space.md), child: Icon(Icons.check_circle_rounded, color: cs.primary))
            else
              _menuFor(nb, s),
            if (reorderIndex != null)
              ReorderableDragStartListener(
                index: reorderIndex,
                child: Padding(padding: const EdgeInsets.all(12), child: Icon(Icons.drag_indicator_rounded, color: cs.onSurfaceVariant)),
              ),
          ],
        ),
        onTap: () => _selected.isNotEmpty || nb.trashed ? _toggleSelect(nb) : widget.onOpen(nb),
        onLongPress: () => _toggleSelect(nb),
      ),
    );
  }

  String _subtitle(Notebook nb, AppStrings s) {
    final parts = <String>[
      s.tr('pages_count', {'count': nb.pageOrder.length}),
      _relative(nb.updatedAt, s),
      if (nb.subject.isNotEmpty) nb.subject,
      ...nb.tags.map((t) => '#$t'),
    ];
    return parts.join(' · ');
  }

  Widget _menuFor(Notebook nb, AppStrings s) => PopupMenuButton<String>(
    tooltip: s.tr('more'),
    icon: const Icon(Icons.more_horiz_rounded),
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
    itemBuilder: (_) {
      PopupMenuItem<String> item(String v, IconData icon, String label, {Color? color}) => PopupMenuItem(
        value: v,
        child: Row(children: [
          Icon(icon, size: 20, color: color ?? Theme.of(context).colorScheme.onSurfaceVariant),
          const SizedBox(width: Space.md),
          Flexible(child: Text(label, style: color == null ? null : TextStyle(color: color))),
        ]),
      );
      final err = Theme.of(context).colorScheme.error;
      return nb.trashed
          ? [
              item('restore', Icons.restore_from_trash_rounded, s.tr('restore')),
              item('delete', Icons.delete_forever_rounded, s.tr('delete_forever'), color: err),
            ]
          : [
              item('open', Icons.menu_book_outlined, s.tr('open')),
              item('rename', Icons.edit_outlined, s.tr('rename')),
              item('cover', Icons.palette_outlined, s.tr('cover')),
              item('subject', Icons.drive_file_move_outline, s.tr('move_to_subject')),
              item('tags', Icons.sell_outlined, s.tr('tags')),
              item('fav', nb.favorite ? Icons.bookmark_remove_outlined : Icons.bookmark_add_outlined, nb.favorite ? s.tr('unfavourite') : s.tr('favourite')),
              item('dup', Icons.copy_all_outlined, s.tr('duplicate')),
              const PopupMenuDivider(),
              item('trash', Icons.delete_outline_rounded, s.tr('move_to_trash'), color: err),
            ];
    },
  );
}

String _relative(String iso, AppStrings s) {
  final t = DateTime.tryParse(iso)?.toLocal();
  if (t == null) return '';
  final d = DateTime.now().difference(t);
  if (d.inMinutes < 1) return s.tr('just_now');
  if (d.inHours < 1) return s.tr('minutes_ago', {'count': d.inMinutes});
  if (d.inDays < 1) return s.tr('hours_ago', {'count': d.inHours});
  if (d.inDays < 7) return s.tr('days_ago', {'count': d.inDays});
  return '${t.day}.${t.month}.${t.year}';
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
    this.hero = true,
    this.snippet,
  });
  final Notebook nb;
  final bool selected, active, selecting, hero;
  final VoidCallback onTap, onLongPress;
  final Widget menu;
  final String? snippet;

  @override
  Widget build(BuildContext context) {
    final s = context.s;
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final title = nb.title.isEmpty ? s.tr('untitled') : nb.title;
    Widget cover = NotebookCover(color: coverColorOf(nb.cover), title: title, favorite: nb.favorite);
    if (hero) cover = Hero(tag: 'cover-${nb.id}', child: cover);
    return Semantics(
      button: true,
      selected: selected,
      label: title,
      child: PressScale(
        child: InkWell(
          onTap: onTap,
          onLongPress: onLongPress,
          borderRadius: BorderRadius.circular(Radii.md),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: AnimatedScale(
                  scale: selected ? 0.92 : 1,
                  duration: Motion.fast,
                  curve: Motion.curve,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      cover,
                      if (selected || active)
                        Positioned.fill(
                          right: 4,
                          bottom: 2,
                          child: IgnorePointer(
                            child: DecoratedBox(
                              decoration: BoxDecoration(
                                borderRadius: const BorderRadius.only(
                                  topLeft: Radius.circular(4),
                                  bottomLeft: Radius.circular(4),
                                  topRight: Radius.circular(Radii.md),
                                  bottomRight: Radius.circular(Radii.md),
                                ),
                                border: Border.all(color: cs.primary, width: 3),
                              ),
                            ),
                          ),
                        ),
                      if (selecting)
                        Positioned(
                          top: 8,
                          left: 20,
                          child: AnimatedSwitcher(
                            duration: Motion.fast,
                            child: Container(
                              key: ValueKey(selected),
                              decoration: BoxDecoration(color: selected ? cs.primary : Colors.black26, shape: BoxShape.circle),
                              child: Icon(
                                selected ? Icons.check_rounded : Icons.circle_outlined,
                                size: 22,
                                color: selected ? cs.onPrimary : Colors.white,
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: Space.xs),
              Row(
                children: [
                  const SizedBox(width: 2),
                  Expanded(
                    child: Text(
                      snippet != null && snippet != nb.title
                          ? snippet!
                          : '${s.tr('pages_count', {'count': nb.pageOrder.length})} · ${_relative(nb.updatedAt, s)}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall?.copyWith(color: cs.onSurfaceVariant),
                    ),
                  ),
                  SizedBox(width: 40, height: 40, child: selecting ? null : menu),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
