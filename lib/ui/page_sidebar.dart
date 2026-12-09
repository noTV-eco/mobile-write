import 'package:material_ui/material_ui.dart';

import '../editor/editor_controller.dart';
import '../l10n/l10n.dart';
import '../theme.dart';
import 'thumbnails.dart';

enum PageAction { duplicate, delete, rotate, moveUp, moveDown, moveToNotebook, paper, addAfter }

/// Thumbnails of all pages: tap to jump, drag to reorder, menu for actions.
class PageSidebar extends StatelessWidget {
  const PageSidebar({super.key, required this.controller, required this.onJump, required this.onAction, this.width = 168});
  final EditorController controller;
  final void Function(String pageId) onJump;
  final void Function(String pageId, PageAction action) onAction;
  final double width;

  @override
  Widget build(BuildContext context) {
    final s = context.s;
    final cs = Theme.of(context).colorScheme;
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final ids = controller.pageIds;
        return Container(
          width: width,
          decoration: BoxDecoration(
            color: cs.surface,
            border: Border(right: BorderSide(color: cs.outlineVariant)),
          ),
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(Space.lg, Space.sm, Space.xs, Space.xs),
                child: Row(children: [
                  Expanded(
                    child: Text(
                      s.tr('pages_count', {'count': ids.length}),
                      style: NoemtTheme.serif(Theme.of(context).textTheme.titleMedium).copyWith(fontSize: 17),
                    ),
                  ),
                  IconButton.filledTonal(
                    tooltip: s.tr('add_page'),
                    icon: const Icon(Icons.add_rounded),
                    onPressed: () => onAction(controller.activePageId ?? ids.last, PageAction.addAfter),
                  ),
                ]),
              ),
              Expanded(
                child: ReorderableListView.builder(
                  buildDefaultDragHandles: false,
                  padding: const EdgeInsets.fromLTRB(Space.md, Space.xs, Space.md, Space.xl),
                  itemCount: ids.length,
                  onReorderItem: (from, to) => controller.reorderPages(from, to),
                  itemBuilder: (context, i) {
                    final id = ids[i];
                    final m = controller.meta(id);
                    final active = id == controller.activePageId;
                    final aspect = m == null ? 0.707 : (m.width / (m.height ?? m.width * 1.414)).clamp(0.4, 2.0);
                    return Padding(
                      key: ValueKey(id),
                      padding: const EdgeInsets.only(bottom: Space.md),
                      child: ReorderableDelayedDragStartListener(
                        index: i,
                        child: Semantics(
                          button: true,
                          selected: active,
                          label: s.tr('page_n', {'page': i + 1}),
                          child: InkWell(
                            onTap: () => onJump(id),
                            borderRadius: BorderRadius.circular(Radii.xs),
                            child: Column(
                              children: [
                                AspectRatio(
                                  aspectRatio: aspect,
                                  child: AnimatedContainer(
                                    duration: Motion.fast,
                                    decoration: BoxDecoration(
                                      borderRadius: BorderRadius.circular(Radii.xs),
                                      border: Border.all(color: active ? cs.primary : cs.outlineVariant.withValues(alpha: 0.6), width: active ? 2.5 : 1),
                                      boxShadow: context.palette.lift(active ? 0.8 : 0.4),
                                    ),
                                    clipBehavior: Clip.antiAlias,
                                    child: PageThumbnail(pageId: id, width: width, version: m?.updatedAt ?? '', fit: BoxFit.cover),
                                  ),
                                ),
                                Row(
                                  children: [
                                    const SizedBox(width: 40),
                                    Expanded(
                                      child: Center(
                                        child: AnimatedContainer(
                                          duration: Motion.fast,
                                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                                          decoration: BoxDecoration(
                                            color: active ? cs.primary : Colors.transparent,
                                            borderRadius: BorderRadius.circular(Radii.sm),
                                          ),
                                          child: Text(
                                            '${i + 1}',
                                            style: Theme.of(context).textTheme.labelMedium?.copyWith(
                                              fontWeight: FontWeight.w700,
                                              color: active ? cs.onPrimary : cs.onSurfaceVariant,
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                    PopupMenuButton<PageAction>(
                                      tooltip: s.tr('page_actions'),
                                      icon: Icon(Icons.more_horiz_rounded, size: 20, color: cs.onSurfaceVariant),
                                      onSelected: (a) => onAction(id, a),
                                      itemBuilder: (_) => [
                                        PopupMenuItem(value: PageAction.addAfter, child: Text(s.tr('add_page_after'))),
                                        PopupMenuItem(value: PageAction.duplicate, child: Text(s.tr('duplicate_page'))),
                                        PopupMenuItem(value: PageAction.paper, child: Text(s.tr('paper'))),
                                        PopupMenuItem(value: PageAction.rotate, child: Text(s.tr('rotate_page'))),
                                        if (i > 0) PopupMenuItem(value: PageAction.moveUp, child: Text(s.tr('move_up'))),
                                        if (i < ids.length - 1) PopupMenuItem(value: PageAction.moveDown, child: Text(s.tr('move_down'))),
                                        PopupMenuItem(value: PageAction.moveToNotebook, child: Text(s.tr('move_to_notebook'))),
                                        PopupMenuItem(value: PageAction.delete, child: Text(s.tr('delete_page'))),
                                      ],
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}
