// Sync status indicator for app bars and a details sheet (last sync, pending
// changes, errors, sync now, sign in).
import 'package:material_ui/material_ui.dart';

import '../app_services.dart';
import '../l10n/app_strings.dart';
import '../l10n/l10n.dart';
import '../sync/sync_engine.dart';
import '../theme.dart';
import 'login_screen.dart';
import 'paper.dart';

IconData syncIcon(SyncStatus s) => switch (s) {
  SyncStatus.disabled => Icons.cloud_off_outlined,
  SyncStatus.signedOut => Icons.cloud_outlined,
  SyncStatus.idle => Icons.cloud_done_outlined,
  SyncStatus.syncing => Icons.cloud_sync_outlined,
  SyncStatus.offline => Icons.cloud_off_rounded,
  SyncStatus.error => Icons.sync_problem_rounded,
};

String syncLabel(AppStrings s, SyncStatus st) => s.tr('sync_${st.name}');

String agoText(AppStrings s, DateTime? t, {DateTime? now}) {
  if (t == null) return s.tr('never');
  final d = (now ?? DateTime.now()).difference(t);
  if (d.inSeconds < 60) return s.tr('just_now');
  if (d.inMinutes < 60) return s.tr('minutes_ago', {'count': d.inMinutes});
  if (d.inHours < 24) return s.tr('hours_ago', {'count': d.inHours});
  return s.tr('days_ago', {'count': d.inDays});
}

class SyncStatusButton extends StatelessWidget {
  const SyncStatusButton({super.key});

  @override
  Widget build(BuildContext context) {
    final sv = context.services;
    final s = context.s;
    return ListenableBuilder(
      listenable: Listenable.merge([sv.sync, sv.account]),
      builder: (context, _) {
        final st = sv.account.signedIn ? sv.sync.status : SyncStatus.signedOut;
        final cs = Theme.of(context).colorScheme;
        final color = switch (st) {
          SyncStatus.error => cs.error,
          SyncStatus.offline => cs.onSurfaceVariant,
          _ => null,
        };
        Widget icon = Icon(syncIcon(st), color: color);
        if (st == SyncStatus.syncing) {
          icon = Stack(alignment: Alignment.center, children: [
            icon,
            const SizedBox(width: 30, height: 30, child: CircularProgressIndicator(strokeWidth: 2)),
          ]);
        }
        return IconButton(tooltip: syncLabel(s, st), icon: icon, onPressed: () => showSyncSheet(context));
      },
    );
  }
}

Future<void> showSyncSheet(BuildContext context) {
  return showModalBottomSheet<void>(context: context, showDragHandle: true, isScrollControlled: true, builder: (_) => const _SyncSheet());
}

class _SyncSheet extends StatefulWidget {
  const _SyncSheet();
  @override
  State<_SyncSheet> createState() => _SyncSheetState();
}

class _SyncSheetState extends State<_SyncSheet> {
  int? _pending;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _loadPending();
  }

  Future<void> _loadPending() async {
    final n = await context.services.sync.pendingCount();
    if (mounted) setState(() => _pending = n);
  }

  @override
  Widget build(BuildContext context) {
    final sv = context.services;
    final s = context.s;
    final tt = Theme.of(context).textTheme;
    return ListenableBuilder(
      listenable: Listenable.merge([sv.sync, sv.account, sv.settings]),
      builder: (context, _) {
        final signedIn = sv.account.signedIn;
        final st = signedIn ? sv.sync.status : SyncStatus.signedOut;
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(Space.xl, 0, Space.xl, Space.xl),
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                IconTile(
                  icon: syncIcon(st),
                  size: 48,
                  color: switch (st) {
                    SyncStatus.error => Theme.of(context).colorScheme.error,
                    SyncStatus.idle => NoemtTheme.success,
                    SyncStatus.offline || SyncStatus.disabled || SyncStatus.signedOut => Theme.of(context).colorScheme.outline,
                    _ => null,
                  },
                ),
                const SizedBox(width: Space.md),
                Expanded(child: Semantics(header: true, child: Text(syncLabel(s, st), style: tt.headlineSmall))),
              ]),
              const SizedBox(height: Space.md),
              if (!signedIn) ...[
                Text(s.tr('sync_signed_out_msg'), style: tt.bodyMedium),
                const SizedBox(height: Space.lg),
                FilledButton.icon(
                  style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52), shape: const RoundedRectangleBorder(borderRadius: Radii.dogEar)),
                  icon: const Icon(Icons.login_rounded),
                  label: Text(s.tr('sign_in')),
                  onPressed: () {
                    Navigator.pop(context);
                    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const LoginScreen()));
                  },
                ),
              ] else ...[
                if (sv.account.session?.email != null) _row(context, Icons.person_outline_rounded, sv.account.session!.email!),
                _row(context, Icons.schedule_rounded, s.tr('last_sync', {'when': agoText(s, sv.sync.lastSync)})),
                if (_pending != null) _row(context, Icons.upload_rounded, s.tr('pending_changes', {'count': _pending!})),
                if (sv.sync.rejectedAssets.isNotEmpty)
                  _row(context, Icons.report_gmailerrorred_rounded, s.tr('assets_rejected', {'count': sv.sync.rejectedAssets.length}), error: true),
                if (sv.sync.conflictCopies > 0) _row(context, Icons.call_split_rounded, s.tr('conflict_copies', {'count': sv.sync.conflictCopies})),
                if (st == SyncStatus.error && sv.sync.lastError != null) _row(context, Icons.error_outline_rounded, sv.sync.lastError!, error: true),
                if (st == SyncStatus.offline) _row(context, Icons.wifi_off_rounded, s.tr('sync_offline_msg')),
                if (!sv.settings.autoSync) _row(context, Icons.pause_circle_outline_rounded, s.tr('auto_sync_off_msg')),
                const SizedBox(height: Space.lg),
                Row(children: [
                  Expanded(
                    child: FilledButton.icon(
                      style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52), shape: const RoundedRectangleBorder(borderRadius: Radii.dogEar)),
                      icon: const Icon(Icons.sync_rounded),
                      label: Text(s.tr('sync_now')),
                      onPressed: st == SyncStatus.syncing
                          ? null
                          : () async {
                              if (!sv.sync.enabled) sv.sync.start(auto: false);
                              await sv.sync.syncNow();
                              await _loadPending();
                            },
                    ),
                  ),
                ]),
              ],
            ]),
          ),
        );
      },
    );
  }

  Widget _row(BuildContext context, IconData icon, String text, {bool error = false}) {
    final cs = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: Space.xs),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Icon(icon, size: 20, color: error ? cs.error : cs.onSurfaceVariant),
        const SizedBox(width: Space.md),
        Expanded(child: Text(text, style: TextStyle(color: error ? cs.error : null))),
      ]),
    );
  }
}
