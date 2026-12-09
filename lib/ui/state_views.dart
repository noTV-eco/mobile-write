import 'dart:async';
import 'dart:io' show SocketException;

import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';

import '../l10n/app_strings.dart';
import '../sync/notes_api.dart';
import '../theme.dart';

/// Maps an exception to a friendly, translated message (never raw exception text).
String friendlyError(AppStrings s, Object error) {
  if (error is UnauthorizedException) return s.tr('signed_out_expired');
  if (error is SocketException || error is http.ClientException || error is TimeoutException) return s.tr('network_error');
  if (error is FormatException) return s.tr('error_unreadable');
  return s.tr('error_action_failed');
}

void tapHaptic() => HapticFeedback.selectionClick();

/// Centered icon + title + message + optional action. Used for empty and error states.
class StatusView extends StatelessWidget {
  const StatusView({
    super.key,
    required this.icon,
    required this.title,
    this.message,
    this.actionLabel,
    this.actionIcon,
    this.onAction,
    this.compact = false,
  });

  factory StatusView.error({Key? key, required AppStrings strings, String? message, VoidCallback? onRetry}) => StatusView(
    key: key,
    icon: Icons.error_outline_rounded,
    title: strings.tr('error_title'),
    message: message ?? strings.tr('error_load_failed'),
    actionLabel: onRetry == null ? null : strings.tr('retry'),
    actionIcon: Icons.refresh_rounded,
    onAction: onRetry,
  );

  final IconData icon;
  final String title;
  final String? message;
  final String? actionLabel;
  final IconData? actionIcon;
  final VoidCallback? onAction;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final content = Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: compact ? 56 : 76,
          height: compact ? 56 : 76,
          decoration: BoxDecoration(color: cs.primary.withValues(alpha: 0.1), shape: BoxShape.circle),
          child: Icon(icon, size: compact ? 28 : 38, color: cs.primary),
        ),
        const SizedBox(height: Space.lg),
        Text(title, textAlign: TextAlign.center, style: theme.textTheme.titleMedium),
        if (message != null && message!.isNotEmpty) ...[
          const SizedBox(height: Space.xs),
          Text(message!, textAlign: TextAlign.center, style: theme.textTheme.bodyMedium?.copyWith(color: cs.onSurfaceVariant)),
        ],
        if (actionLabel != null && onAction != null) ...[
          const SizedBox(height: Space.lg),
          FilledButton.tonalIcon(onPressed: onAction, icon: Icon(actionIcon ?? Icons.arrow_forward_rounded), label: Text(actionLabel!)),
        ],
      ],
    );
    return LayoutBuilder(
      builder: (context, constraints) => SingleChildScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        child: ConstrainedBox(
          constraints: BoxConstraints(
            minHeight: constraints.hasBoundedHeight ? constraints.maxHeight : 0,
            minWidth: constraints.hasBoundedWidth ? constraints.maxWidth : 0,
          ),
          child: Center(
            child: Padding(
              padding: const EdgeInsets.all(Space.xl),
              child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 380), child: content),
            ),
          ),
        ),
      ),
    );
  }
}

/// Pulsing placeholder used while content loads.
class SkeletonPulse extends StatefulWidget {
  const SkeletonPulse({super.key, required this.child});
  final Widget child;
  @override
  State<SkeletonPulse> createState() => _SkeletonPulseState();
}

class _SkeletonPulseState extends State<SkeletonPulse> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 1100))..repeat(reverse: true);
  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (MediaQuery.of(context).disableAnimations) return widget.child;
    return FadeTransition(opacity: Tween(begin: 0.45, end: 1.0).animate(CurvedAnimation(parent: _c, curve: Curves.easeInOut)), child: widget.child);
  }
}

class SkeletonGrid extends StatelessWidget {
  const SkeletonGrid({super.key, this.count = 6});
  final int count;
  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return ExcludeSemantics(
      child: SkeletonPulse(
        child: GridView.builder(
          padding: const EdgeInsets.all(Space.lg),
          physics: const NeverScrollableScrollPhysics(),
          gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(maxCrossAxisExtent: 200, childAspectRatio: 0.66, crossAxisSpacing: Space.lg, mainAxisSpacing: Space.lg),
          itemCount: count,
          itemBuilder: (_, _) => Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(child: Container(decoration: BoxDecoration(color: cs.onSurface.withValues(alpha: 0.08), borderRadius: BorderRadius.circular(Radii.md)))),
              const SizedBox(height: Space.sm),
              Container(height: 12, width: 100, color: cs.onSurface.withValues(alpha: 0.08)),
            ],
          ),
        ),
      ),
    );
  }
}

/// Snackbar helper.
void showMessage(BuildContext context, String text, {String? actionLabel, VoidCallback? onAction}) {
  final m = ScaffoldMessenger.maybeOf(context);
  if (m == null) return;
  m.hideCurrentSnackBar();
  m.showSnackBar(SnackBar(
    content: Text(text),
    action: actionLabel == null || onAction == null ? null : SnackBarAction(label: actionLabel, onPressed: onAction),
  ));
}

/// Confirmation dialog; returns true when confirmed.
Future<bool> confirm(BuildContext context, {required String title, String? message, required String action, required String cancel, bool destructive = false}) async {
  final cs = Theme.of(context).colorScheme;
  final r = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(title),
      content: message == null ? null : Text(message),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(cancel)),
        FilledButton(
          style: destructive ? FilledButton.styleFrom(backgroundColor: cs.error, foregroundColor: cs.onError) : null,
          onPressed: () => Navigator.pop(ctx, true),
          child: Text(action),
        ),
      ],
    ),
  );
  return r == true;
}

/// Text input dialog.
Future<String?> promptText(BuildContext context, {required String title, String initial = '', String? hint, required String action, required String cancel}) {
  final ctl = TextEditingController(text: initial);
  return showDialog<String>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(title),
      content: TextField(
        controller: ctl,
        autofocus: true,
        decoration: InputDecoration(hintText: hint),
        textCapitalization: TextCapitalization.sentences,
        onSubmitted: (v) => Navigator.pop(ctx, v.trim()),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx), child: Text(cancel)),
        FilledButton(onPressed: () => Navigator.pop(ctx, ctl.text.trim()), child: Text(action)),
      ],
    ),
  );
}
