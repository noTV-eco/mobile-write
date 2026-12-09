import 'dart:async';
import 'dart:io' show SocketException;

import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';

import '../l10n/app_strings.dart';
import '../sync/notes_api.dart';
import '../theme.dart';
import 'paper.dart';

/// Maps an exception to a friendly, translated message (never raw exception text).
String friendlyError(AppStrings s, Object error) {
  if (error is UnauthorizedException) return s.tr('signed_out_expired');
  if (error is SocketException || error is http.ClientException || error is TimeoutException) return s.tr('network_error');
  if (error is FormatException) return s.tr('error_unreadable');
  return s.tr('error_action_failed');
}

void tapHaptic() => HapticFeedback.selectionClick();

/// Centered paper illustration + serif title + message + optional action.
/// Used for empty and error states.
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
    this.error = false,
  });

  factory StatusView.error({Key? key, required AppStrings strings, String? message, VoidCallback? onRetry}) => StatusView(
    key: key,
    icon: Icons.error_outline_rounded,
    title: strings.tr('error_title'),
    message: message ?? strings.tr('error_load_failed'),
    actionLabel: onRetry == null ? null : strings.tr('retry'),
    actionIcon: Icons.refresh_rounded,
    onAction: onRetry,
    error: true,
  );

  final IconData icon;
  final String title;
  final String? message;
  final String? actionLabel;
  final IconData? actionIcon;
  final VoidCallback? onAction;
  final bool compact;

  /// Tints the illustration with the error colour.
  final bool error;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final content = Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        PaperIllustration(icon: icon, color: error ? cs.error : null, size: compact ? 0.75 : 1),
        SizedBox(height: compact ? Space.lg : Space.xl),
        Semantics(
          header: true,
          child: Text(title, textAlign: TextAlign.center, style: compact ? theme.textTheme.titleLarge : theme.textTheme.headlineSmall),
        ),
        if (message != null && message!.isNotEmpty) ...[
          const SizedBox(height: Space.sm),
          Text(message!, textAlign: TextAlign.center, style: theme.textTheme.bodyMedium?.copyWith(color: cs.onSurfaceVariant)),
        ],
        if (actionLabel != null && onAction != null) ...[
          const SizedBox(height: Space.xl),
          FilledButton.icon(
            style: FilledButton.styleFrom(shape: const RoundedRectangleBorder(borderRadius: Radii.dogEar)),
            onPressed: onAction,
            icon: Icon(actionIcon ?? Icons.arrow_forward_rounded),
            label: Text(actionLabel!),
          ),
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
              child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 360), child: Entrance(index: 0, child: content)),
            ),
          ),
        ),
      ),
    );
  }
}

/// Notebook-shaped placeholders with a moving sheen while the library loads.
class SkeletonGrid extends StatelessWidget {
  const SkeletonGrid({super.key, this.count = 6});
  final int count;
  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final block = cs.onSurface.withValues(alpha: 0.07);
    return ExcludeSemantics(
      child: Shimmer(
        child: GridView.builder(
          padding: const EdgeInsets.fromLTRB(Space.lg, Space.lg, Space.lg, Space.lg),
          physics: const NeverScrollableScrollPhysics(),
          gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(maxCrossAxisExtent: 190, childAspectRatio: 0.66, crossAxisSpacing: Space.lg, mainAxisSpacing: Space.xl),
          itemCount: count,
          itemBuilder: (_, _) => Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Container(
                  decoration: BoxDecoration(
                    color: block,
                    borderRadius: const BorderRadius.only(
                      topLeft: Radius.circular(3),
                      bottomLeft: Radius.circular(3),
                      topRight: Radius.circular(Radii.md),
                      bottomRight: Radius.circular(Radii.md),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: Space.sm),
              Container(height: 10, width: 90, decoration: BoxDecoration(color: block, borderRadius: BorderRadius.circular(5))),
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
