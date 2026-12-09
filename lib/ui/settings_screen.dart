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
import 'login_screen.dart';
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

  Widget _section(BuildContext context, String title) => Padding(
    padding: const EdgeInsets.fromLTRB(Space.lg, Space.xl, Space.lg, Space.xs),
    child: Semantics(
      header: true,
      child: Text(title, style: Theme.of(context).textTheme.titleSmall?.copyWith(color: Theme.of(context).colorScheme.primary)),
    ),
  );

  Widget _switch(String title, bool value, ValueChanged<bool> onChanged, {String? subtitle}) => SwitchListTile(
    title: Text(title),
    subtitle: subtitle == null ? null : Text(subtitle),
    value: value,
    onChanged: onChanged,
  );

  Widget _choice<T>(String title, T value, List<T> values, String Function(T) label, ValueChanged<T> onChanged) => ListTile(
    title: Text(title),
    subtitle: Text(label(value)),
    trailing: const Icon(Icons.expand_more_rounded),
    onTap: () async {
      final picked = await showModalBottomSheet<T>(
        context: context,
        showDragHandle: true,
        builder: (ctx) => SafeArea(
          child: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: Space.xl),
                child: Text(title, style: Theme.of(ctx).textTheme.titleMedium),
              ),
              const SizedBox(height: Space.sm),
              for (final v in values)
                ListTile(
                  title: Text(label(v)),
                  trailing: v == value ? const Icon(Icons.check_rounded) : null,
                  selected: v == value,
                  onTap: () => Navigator.pop(ctx, v),
                ),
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
    return Scaffold(
      appBar: AppBar(title: Text(s.tr('settings'))),
      body: ListenableBuilder(
        listenable: Listenable.merge([sv.settings, sv.account, sv.sync, sv.recognition]),
        builder: (context, _) {
          final st = sv.settings;
          void set(void Function(Settings) f) => st.update(f);
          return ListView(
            padding: const EdgeInsets.only(bottom: Space.xxl),
            children: [
              _account(context, s),
              _section(context, s.tr('settings_tools')),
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
              _section(context, s.tr('settings_input')),
              _switch(s.tr('finger'), st.fingerDrawing, (v) => set((x) => x.fingerDrawing = v), subtitle: s.tr('finger_hint')),
              _switch(s.tr('pen_only'), st.autoPenOnly, (v) => set((x) => x.autoPenOnly = v), subtitle: s.tr('pen_only_hint')),
              _choice<PalmSensitivity>(s.tr('palm_rejection'), st.palm, PalmSensitivity.values, (v) => s.tr('palm_${v.name}'), (v) => set((x) => x.palm = v)),
              _choice<PenAction>(s.tr('pen_button'), st.penButton, PenAction.values, (v) => s.tr('action_${v.name}'), (v) => set((x) => x.penButton = v)),
              _choice<PenAction>(s.tr('pencil_double_tap'), st.pencilDoubleTap, PenAction.values, (v) => s.tr('action_${v.name}'), (v) => set((x) => x.pencilDoubleTap = v)),
              _choice<PenAction>(s.tr('pencil_squeeze'), st.pencilSqueeze, PenAction.values, (v) => s.tr('action_${v.name}'), (v) => set((x) => x.pencilSqueeze = v)),
              _section(context, s.tr('settings_appearance')),
              _choice<AppThemeMode>(s.tr('theme'), st.theme, AppThemeMode.values, (v) => s.tr('theme_${v.name}'), (v) => set((x) => x.theme = v)),
              _switch(s.tr('float_palette'), st.palettefloating, (v) => set((x) => x.palettefloating = v)),
              _section(context, s.tr('settings_recognition')),
              _switch(s.tr('recognition'), st.recognition, (v) => set((x) => x.recognition = v), subtitle: s.tr('recognition_hint')),
              if (!sv.recognition.available)
                ListTile(leading: const Icon(Icons.info_outline_rounded), title: Text(s.tr('recognition_unavailable')))
              else
                for (final lang in recognitionModels.keys) _model(context, s, lang),
              _section(context, s.tr('settings_sync')),
              _switch(s.tr('auto_sync'), st.autoSync, (v) => set((x) => x.autoSync = v), subtitle: s.tr('auto_sync_hint')),
              _section(context, s.tr('settings_storage')),
              ListTile(
                leading: const Icon(Icons.sd_storage_outlined),
                title: Text(s.tr('storage_used')),
                subtitle: Text(
                  _usage == null
                      ? s.tr('loading')
                      : s.tr('storage_detail', {'pages': formatBytes(_usage!.$1), 'assets': formatBytes(_usage!.$2)}),
                ),
              ),
              ListTile(
                leading: const Icon(Icons.cleaning_services_outlined),
                title: Text(s.tr('free_space')),
                subtitle: Text(s.tr('free_space_hint')),
                enabled: !_busy,
                onTap: _freeSpace,
              ),
              _section(context, s.tr('about')),
              ListTile(leading: const Icon(Icons.info_outline_rounded), title: const Text('noemt Write'), subtitle: Text(s.tr('about_text'))),
            ],
          );
        },
      ),
    );
  }

  Widget _account(BuildContext context, AppStrings s) {
    final acc = sv.account;
    if (!acc.signedIn) {
      return ListTile(
        leading: const CircleAvatar(child: Icon(Icons.person_outline_rounded)),
        title: Text(s.tr('sign_in')),
        subtitle: Text(s.tr('sync_signed_out_msg')),
        onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const LoginScreen())),
      );
    }
    final st = sv.settings.autoSync ? sv.sync.status : SyncStatus.disabled;
    return Column(children: [
      ListTile(
        leading: const CircleAvatar(child: Icon(Icons.person_rounded)),
        title: Text(acc.session?.displayName ?? acc.session?.email ?? s.tr('signed_in')),
        subtitle: Text('${syncLabel(s, st)} · ${s.tr('last_sync', {'when': agoText(s, sv.sync.lastSync)})}'),
        trailing: IconButton(tooltip: s.tr('sync_now'), icon: const Icon(Icons.sync_rounded), onPressed: sv.sync.syncNow),
      ),
      Align(
        alignment: AlignmentDirectional.centerEnd,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: Space.lg),
          child: TextButton.icon(
            icon: const Icon(Icons.logout_rounded),
            label: Text(s.tr('sign_out')),
            onPressed: () async {
              final ok = await confirm(context, title: s.tr('sign_out_q'), message: s.tr('sign_out_msg'), action: s.tr('sign_out'), cancel: s.tr('cancel'));
              if (ok) await acc.signOut();
            },
          ),
        ),
      ),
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
      leading: const Icon(Icons.translate_rounded),
      title: Text(name),
      subtitle: Text(s.tr('model_${state.name}')),
      trailing: SizedBox(width: NoemtTheme.minTap, height: NoemtTheme.minTap, child: Center(child: trailing)),
    );
  }
}
