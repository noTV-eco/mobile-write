// Settings: tools, input, appearance, handwriting recognition, sync, storage.
import 'package:material_ui/material_ui.dart';

import '../app_services.dart';
import '../data/settings.dart';
import '../editor/tools.dart';
import '../ink/model.dart';
import '../l10n/app_strings.dart';
import '../l10n/l10n.dart';
import '../recognition/recognizer.dart';
import '../sync/sync_engine.dart';
import '../theme.dart';
import 'brand.dart';
import 'login_screen.dart';
import 'paper.dart';
import 'state_views.dart';
import 'sync_status.dart';

String formatBytes(int b) {
  if (b < 1024) return '$b B';
  if (b < 1024 * 1024) return '${(b / 1024).toStringAsFixed(0)} KB';
  if (b < 1024 * 1024 * 1024) return '${(b / 1024 / 1024).toStringAsFixed(1)} MB';
  return '${(b / 1024 / 1024 / 1024).toStringAsFixed(2)} GB';
}

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  (int, int)? _usage;
  bool _busy = false;

  AppServices get sv => context.services;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _loadUsage());
  }

  Future<void> _loadUsage() async {
    try {
      final u = await sv.store.storageUsage();
      if (mounted) setState(() => _usage = u);
    } catch (_) {}
  }

  Future<void> _freeSpace() async {
    final s = context.s;
    setState(() => _busy = true);
    try {
      final freed = await sv.store.pruneAssets(await sv.library.referencedAssets());
      if (mounted) showMessage(context, s.tr('space_freed', {'size': formatBytes(freed)}));
      await _loadUsage();
    } catch (e) {
      if (mounted) showMessage(context, friendlyError(s, e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _section(BuildContext context, String title) => SectionLabel(title);

  Widget _switch(String title, bool value, ValueChanged<bool> onChanged, {String? subtitle}) => SwitchListTile(
    title: Text(title),
    subtitle: subtitle == null ? null : Text(subtitle),
    value: value,
    onChanged: onChanged,
  );

  Widget _choice<T>(String title, T value, List<T> values, String Function(T) label, ValueChanged<T> onChanged) => ListTile(
    title: Text(title),
    subtitle: Text(label(value), style: TextStyle(color: Theme.of(context).colorScheme.primary, fontWeight: FontWeight.w600)),
    trailing: Icon(Icons.chevron_right_rounded, color: Theme.of(context).colorScheme.onSurfaceVariant),
    onTap: () async {
      final picked = await showModalBottomSheet<T>(
        context: context,
        isScrollControlled: true,
        builder: (ctx) => SafeArea(
          child: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              SheetTitle(title),
              for (final v in values)
                ListTile(
                  contentPadding: const EdgeInsets.symmetric(horizontal: Space.xl),
                  title: Text(label(v)),
                  trailing: AnimatedOpacity(
                    duration: Motion.fast,
                    opacity: v == value ? 1 : 0,
                    child: Icon(Icons.check_circle_rounded, color: Theme.of(ctx).colorScheme.primary),
                  ),
                  selected: v == value,
                  onTap: () => Navigator.pop(ctx, v),
                ),
              const SizedBox(height: Space.md),
            ]),
          ),
        ),
      );
      if (picked != null) onChanged(picked);
    },
  );

  @override
  Widget build(BuildContext context) {
    final s = context.s;
    final width = MediaQuery.sizeOf(context).width;
    final side = width > 760 ? (width - 720) / 2 : 0.0;
    return Scaffold(
      appBar: AppBar(title: Text(s.tr('settings'))),
      body: ListenableBuilder(
        listenable: Listenable.merge([sv.settings, sv.account, sv.sync, sv.recognition]),
        builder: (context, _) {
          final st = sv.settings;
          void set(void Function(Settings) f) => st.update(f);
          return ListView(
            padding: EdgeInsets.fromLTRB(side, Space.sm, side, Space.xxl + MediaQuery.paddingOf(context).bottom),
            children: [
              _account(context, s),
              _section(context, s.tr('settings_tools')),
              PaperGroup(children: [
                _choice<String>(
                  s.tr('default_tool'),
                  st.defaultTool,
                  [for (final t in EditorTool.values) if (t.isInk) t.name],
                  (v) => s.tr('tool_$v'),
                  (v) => set((x) => x.defaultTool = v),
                ),
                _choice<String>(s.tr('default_template'), st.defaultTemplate, paperTemplates, (v) => s.tr('paper_$v'), (v) => set((x) => x.defaultTemplate = v)),
                _choice<String>(s.tr('default_size'), st.defaultSize, PaperSize.presets.keys.toList(), (v) => s.tr('size_$v'), (v) => set((x) => x.defaultSize = v)),
                _switch(s.tr('shape_snap'), st.shapeSnap, (v) => set((x) => x.shapeSnap = v), subtitle: s.tr('shape_snap_hint')),
                _switch(s.tr('haptics'), st.haptics, (v) => set((x) => x.haptics = v)),
              ]),
              _section(context, s.tr('settings_input')),
              PaperGroup(children: [
                _switch(s.tr('finger'), st.fingerDrawing, (v) => set((x) => x.fingerDrawing = v), subtitle: s.tr('finger_hint')),
                _switch(s.tr('pen_only'), st.autoPenOnly, (v) => set((x) => x.autoPenOnly = v), subtitle: s.tr('pen_only_hint')),
                _choice<PalmSensitivity>(s.tr('palm_rejection'), st.palm, PalmSensitivity.values, (v) => s.tr('palm_${v.name}'), (v) => set((x) => x.palm = v)),
                _choice<PenAction>(s.tr('pen_button'), st.penButton, PenAction.values, (v) => s.tr('action_${v.name}'), (v) => set((x) => x.penButton = v)),
                _choice<PenAction>(s.tr('pencil_double_tap'), st.pencilDoubleTap, PenAction.values, (v) => s.tr('action_${v.name}'), (v) => set((x) => x.pencilDoubleTap = v)),
                _choice<PenAction>(s.tr('pencil_squeeze'), st.pencilSqueeze, PenAction.values, (v) => s.tr('action_${v.name}'), (v) => set((x) => x.pencilSqueeze = v)),
              ]),
              _section(context, s.tr('settings_appearance')),
              PaperGroup(children: [
                _ThemePicker(value: st.theme, onChanged: (v) => set((x) => x.theme = v)),
                _switch(s.tr('float_palette'), st.palettefloating, (v) => set((x) => x.palettefloating = v)),
              ]),
              _section(context, s.tr('settings_recognition')),
              PaperGroup(children: [
                _switch(s.tr('recognition'), st.recognition, (v) => set((x) => x.recognition = v), subtitle: s.tr('recognition_hint')),
                if (!sv.recognition.available)
                  ListTile(leading: const Icon(Icons.info_outline_rounded), title: Text(s.tr('recognition_unavailable')))
                else
                  for (final lang in recognitionModels.keys) _model(context, s, lang),
              ]),
              _section(context, s.tr('settings_sync')),
              PaperGroup(children: [
                _switch(s.tr('auto_sync'), st.autoSync, (v) => set((x) => x.autoSync = v), subtitle: s.tr('auto_sync_hint')),
              ]),
              _section(context, s.tr('settings_storage')),
              PaperGroup(children: [
                ListTile(
                  leading: const IconTile(icon: Icons.sd_storage_outlined),
                  title: Text(s.tr('storage_used')),
                  subtitle: AnimatedSwitcher(
                    duration: Motion.fast,
                    child: Text(
                      _usage == null
                          ? s.tr('loading')
                          : s.tr('storage_detail', {'pages': formatBytes(_usage!.$1), 'assets': formatBytes(_usage!.$2)}),
                      key: ValueKey(_usage == null),
                    ),
                  ),
                ),
                ListTile(
                  leading: IconTile(icon: Icons.cleaning_services_outlined, color: Theme.of(context).colorScheme.secondary),
                  title: Text(s.tr('free_space')),
                  subtitle: Text(s.tr('free_space_hint')),
                  trailing: _busy ? const SizedBox.square(dimension: 22, child: CircularProgressIndicator(strokeWidth: 2.4)) : null,
                  enabled: !_busy,
                  onTap: _freeSpace,
                ),
              ]),
              _section(context, s.tr('about')),
              PaperGroup(children: [
                Padding(
                  padding: const EdgeInsets.all(Space.lg),
                  child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    const BrandLogo(size: 48),
                    const SizedBox(width: Space.lg),
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(s.tr('title'), style: Theme.of(context).textTheme.titleLarge),
                        const SizedBox(height: Space.xs),
                        Text(s.tr('about_text'), style: Theme.of(context).textTheme.bodyMedium?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant)),
                      ]),
                    ),
                  ]),
                ),
              ]),
            ],
          );
        },
      ),
    );
  }

  Widget _account(BuildContext context, AppStrings s) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final acc = sv.account;
    Widget card(List<Widget> children) => Padding(
      padding: const EdgeInsets.fromLTRB(Space.lg, Space.sm, Space.lg, 0),
      child: Container(
        padding: const EdgeInsets.all(Space.lg + 4),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(Radii.xl),
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [cs.primaryContainer, Color.alphaBlend(cs.primaryContainer.withValues(alpha: 0.35), cs.surface)],
          ),
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: children),
      ),
    );
    if (!acc.signedIn) {
      return card([
        Row(children: [
          const BrandLogo(size: 44),
          const SizedBox(width: Space.md),
          Expanded(child: Text(s.tr('sign_in_title'), style: theme.textTheme.titleLarge?.copyWith(color: cs.onPrimaryContainer))),
        ]),
        const SizedBox(height: Space.md),
        Text(s.tr('sync_signed_out_msg'), style: theme.textTheme.bodyMedium?.copyWith(color: cs.onPrimaryContainer.withValues(alpha: 0.85))),
        const SizedBox(height: Space.lg),
        FilledButton.icon(
          style: FilledButton.styleFrom(shape: const RoundedRectangleBorder(borderRadius: Radii.dogEar)),
          icon: const Icon(Icons.login_rounded),
          label: Text(s.tr('sign_in')),
          onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const LoginScreen())),
        ),
      ]);
    }
    final st = sv.settings.autoSync ? sv.sync.status : SyncStatus.disabled;
    final name = acc.session?.displayName ?? acc.session?.email ?? s.tr('signed_in');
    final initial = name.trim().isEmpty ? '?' : name.trim().characters.first.toUpperCase();
    return card([
      Row(children: [
        CircleAvatar(
          radius: 26,
          backgroundColor: cs.primary,
          foregroundColor: cs.onPrimary,
          child: Text(initial, style: NoemtTheme.serif(theme.textTheme.titleLarge).copyWith(color: cs.onPrimary)),
        ),
        const SizedBox(width: Space.md),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: theme.textTheme.titleLarge?.copyWith(color: cs.onPrimaryContainer)),
            if (acc.session?.email != null && acc.session?.displayName != null)
              Text(
                acc.session!.email!,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodyMedium?.copyWith(color: cs.onPrimaryContainer.withValues(alpha: 0.8)),
              ),
          ]),
        ),
      ]),
      const SizedBox(height: Space.md),
      Row(children: [
        Icon(syncIcon(st), size: 18, color: st == SyncStatus.error ? cs.error : cs.onPrimaryContainer),
        const SizedBox(width: Space.sm),
        Expanded(
          child: Text(
            '${syncLabel(s, st)} · ${s.tr('last_sync', {'when': agoText(s, sv.sync.lastSync)})}',
            style: theme.textTheme.bodyMedium?.copyWith(color: cs.onPrimaryContainer),
          ),
        ),
      ]),
      const SizedBox(height: Space.md),
      Wrap(spacing: Space.sm, runSpacing: Space.sm, children: [
        FilledButton.tonalIcon(
          style: FilledButton.styleFrom(backgroundColor: cs.surface, foregroundColor: cs.primary),
          icon: const Icon(Icons.sync_rounded),
          label: Text(s.tr('sync_now')),
          onPressed: sv.sync.syncNow,
        ),
        TextButton.icon(
          style: TextButton.styleFrom(foregroundColor: cs.onPrimaryContainer),
          icon: const Icon(Icons.logout_rounded),
          label: Text(s.tr('sign_out')),
          onPressed: () async {
            final ok = await confirm(context, title: s.tr('sign_out_q'), message: s.tr('sign_out_msg'), action: s.tr('sign_out'), cancel: s.tr('cancel'));
            if (ok) await acc.signOut();
          },
        ),
      ]),
    ]);
  }

  Widget _model(BuildContext context, AppStrings s, String lang) {
    final state = sv.recognition.states[lang] ?? ModelState.unknown;
    final name = s.tr('lang_$lang');
    final Widget trailing = switch (state) {
      ModelState.downloading => const SizedBox.square(dimension: 24, child: CircularProgressIndicator(strokeWidth: 2.4)),
      ModelState.ready => IconButton(
        tooltip: s.tr('model_delete'),
        icon: const Icon(Icons.delete_outline_rounded),
        onPressed: () => sv.recognition.deleteModel(lang),
      ),
      ModelState.unavailable => const Icon(Icons.block_rounded),
      _ => IconButton(
        tooltip: s.tr('model_download'),
        icon: const Icon(Icons.download_rounded),
        onPressed: () async {
          final ok = await sv.recognition.download(lang);
          if (!ok && context.mounted) showMessage(context, s.tr('model_failed'));
        },
      ),
    };
    return ListTile(
      leading: IconTile(icon: Icons.translate_rounded, color: state == ModelState.ready ? NoemtTheme.success : null),
      title: Text(name),
      subtitle: Text(s.tr('model_${state.name}')),
      trailing: SizedBox(width: NoemtTheme.minTap, height: NoemtTheme.minTap, child: Center(child: trailing)),
    );
  }
}

/// Theme choice as four small paper swatches.
class _ThemePicker extends StatelessWidget {
  const _ThemePicker({required this.value, required this.onChanged});
  final AppThemeMode value;
  final ValueChanged<AppThemeMode> onChanged;

  @override
  Widget build(BuildContext context) {
    final s = context.s;
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    (Color, Color, Color) swatch(AppThemeMode m) {
      final t = switch (m) {
        AppThemeMode.dark => NoemtTheme.dark(),
        AppThemeMode.paper => NoemtTheme.paper(),
        _ => NoemtTheme.light(),
      };
      return (t.scaffoldBackgroundColor, t.colorScheme.surface, t.colorScheme.primary);
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(Space.lg, Space.md, Space.lg, Space.md),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(s.tr('theme'), style: theme.listTileTheme.titleTextStyle),
        const SizedBox(height: Space.md),
        Row(children: [
          for (final m in AppThemeMode.values)
            Expanded(
              child: Semantics(
                button: true,
                selected: m == value,
                label: s.tr('theme_${m.name}'),
                excludeSemantics: true,
                child: InkWell(
                  borderRadius: BorderRadius.circular(Radii.md),
                  onTap: () => onChanged(m),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 3, vertical: Space.xs),
                    child: Column(children: [
                      AnimatedContainer(
                        duration: Motion.fast,
                        height: 56,
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(Radii.md),
                          border: Border.all(color: m == value ? cs.primary : cs.outlineVariant, width: m == value ? 2.5 : 1),
                        ),
                        clipBehavior: Clip.antiAlias,
                        child: m == AppThemeMode.system
                            ? Row(children: [
                                Expanded(child: _Swatch(colors: swatch(AppThemeMode.light))),
                                Expanded(child: _Swatch(colors: swatch(AppThemeMode.dark))),
                              ])
                            : _Swatch(colors: swatch(m)),
                      ),
                      const SizedBox(height: Space.xs),
                      Text(
                        s.tr('theme_${m.name}'),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.labelMedium?.copyWith(
                          color: m == value ? cs.primary : cs.onSurfaceVariant,
                          fontWeight: m == value ? FontWeight.w700 : FontWeight.w500,
                        ),
                      ),
                    ]),
                  ),
                ),
              ),
            ),
        ]),
      ]),
    );
  }
}

class _Swatch extends StatelessWidget {
  const _Swatch({required this.colors});
  final (Color, Color, Color) colors;
  @override
  Widget build(BuildContext context) => ColoredBox(
    color: colors.$1,
    child: Padding(
      padding: const EdgeInsets.fromLTRB(8, 10, 8, 0),
      child: DecoratedBox(
        decoration: BoxDecoration(color: colors.$2, borderRadius: const BorderRadius.vertical(top: Radius.circular(4))),
        child: Align(
          alignment: Alignment.topLeft,
          child: Container(margin: const EdgeInsets.all(6), width: 18, height: 4, decoration: BoxDecoration(color: colors.$3, borderRadius: BorderRadius.circular(2))),
        ),
      ),
    ),
  );
}
