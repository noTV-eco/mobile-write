// Full-screen presentation: one page at a time on black, a fading laser
// pointer for pen and finger, keyboard/clicker navigation.
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../app_services.dart';
import '../editor/editor_controller.dart';
import '../editor/ink_canvas.dart';
import '../editor/tools.dart';
import '../l10n/l10n.dart';
import '../theme.dart';

class PresentationScreen extends StatefulWidget {
  const PresentationScreen({super.key, required this.controller});
  final EditorController controller;
  @override
  State<PresentationScreen> createState() => _PresentationScreenState();
}

class _PresentationScreenState extends State<PresentationScreen> {
  final _canvas = GlobalKey<InkCanvasState>();
  bool _chrome = true;

  EditorController get c => widget.controller;

  @override
  void initState() {
    super.initState();
    c.clearSelection();
    c.tools.select(EditorTool.laser);
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
  }

  @override
  void dispose() {
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    super.dispose();
  }

  void _go(int delta) {
    final i = (c.activeIndex + delta).clamp(0, c.pageIds.length - 1);
    final id = c.pageIds[i];
    c.setActivePage(id);
    _canvas.currentState?.jumpToPage(id);
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final s = context.s;
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.arrowRight): () => _go(1),
        const SingleActivator(LogicalKeyboardKey.arrowDown): () => _go(1),
        const SingleActivator(LogicalKeyboardKey.pageDown): () => _go(1),
        const SingleActivator(LogicalKeyboardKey.space): () => _go(1),
        const SingleActivator(LogicalKeyboardKey.arrowLeft): () => _go(-1),
        const SingleActivator(LogicalKeyboardKey.arrowUp): () => _go(-1),
        const SingleActivator(LogicalKeyboardKey.pageUp): () => _go(-1),
        const SingleActivator(LogicalKeyboardKey.escape): () => Navigator.pop(context),
      },
      child: Focus(
        autofocus: true,
        child: Scaffold(
          backgroundColor: Colors.black,
          body: Stack(children: [
            Positioned.fill(
              child: InkCanvas(
                key: _canvas,
                controller: c,
                settings: context.services.settings,
                presentation: true,
                onViewportChanged: () => setState(() {}),
              ),
            ),
            // Tap the top edge to show/hide the controls.
            Positioned(
              left: 0,
              right: 0,
              top: 0,
              height: 24,
              child: GestureDetector(behavior: HitTestBehavior.translucent, onTap: () => setState(() => _chrome = !_chrome)),
            ),
            AnimatedPositioned(
              duration: Motion.medium,
              curve: Motion.curve,
              left: 0,
              right: 0,
              bottom: _chrome ? 0 : -120,
              child: SafeArea(
                top: false,
                child: Padding(
                  padding: const EdgeInsets.all(Space.md),
                  child: Center(
                    child: Material(
                      color: Colors.black.withValues(alpha: 0.7),
                      borderRadius: BorderRadius.circular(Radii.lg),
                      child: IconTheme(
                        data: const IconThemeData(color: Colors.white),
                        child: Row(mainAxisSize: MainAxisSize.min, children: [
                          IconButton(tooltip: s.tr('previous_page'), icon: const Icon(Icons.chevron_left_rounded), onPressed: c.activeIndex > 0 ? () => _go(-1) : null),
                          Padding(
                            padding: const EdgeInsets.symmetric(horizontal: Space.sm),
                            child: Text('${c.activeIndex + 1} / ${c.pageIds.length}', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600)),
                          ),
                          IconButton(
                            tooltip: s.tr('next_page'),
                            icon: const Icon(Icons.chevron_right_rounded),
                            onPressed: c.activeIndex < c.pageIds.length - 1 ? () => _go(1) : null,
                          ),
                          const SizedBox(width: Space.sm),
                          IconButton(tooltip: s.tr('hide_controls'), icon: const Icon(Icons.visibility_off_outlined), onPressed: () => setState(() => _chrome = false)),
                          IconButton(tooltip: s.tr('end_presentation'), icon: const Icon(Icons.close_rounded), onPressed: () => Navigator.pop(context)),
                        ]),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ]),
        ),
      ),
    );
  }
}
