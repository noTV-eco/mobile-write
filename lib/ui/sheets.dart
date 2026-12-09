// Bottom sheets: new notebook, paper (template/size/colour), cover picker.
import 'package:material_ui/material_ui.dart';

import '../data/library.dart';
import '../ink/model.dart';
import '../l10n/l10n.dart';
import '../theme.dart';
import 'paper.dart';
import 'thumbnails.dart';

const paperColors = ['#FFFFFF', '#FBF6EA', '#FFF8D6', '#EEF4FB', '#F1F7EE', '#2B2D33', '#151619'];

class NewNotebookResult {
  const NewNotebookResult({required this.title, required this.subject, required this.cover, required this.template, required this.size, required this.paperColor});
  final String title, subject, cover, template, paperColor;
  final PaperSize size;
}

Widget _sectionTitle(BuildContext context, String text) =>
    SectionLabel(text, padding: const EdgeInsets.fromLTRB(0, Space.xl, 0, Space.sm));

class ColorDots extends StatelessWidget {
  const ColorDots({super.key, required this.colors, required this.selected, required this.onSelect, this.labelKey = 'color'});
  final List<String> colors;
  final String? selected;
  final ValueChanged<String> onSelect;
  final String labelKey;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Wrap(
      spacing: 2,
      runSpacing: 2,
      children: [
        for (final c in colors)
          Semantics(
            selected: c == selected,
            button: true,
            label: '${context.s.tr(labelKey)} $c',
            child: InkResponse(
              onTap: () => onSelect(c),
              radius: 26,
              child: SizedBox(
                width: 48,
                height: 48,
                child: Center(
                  child: AnimatedContainer(
                    duration: Motion.fast,
                    curve: Motion.curve,
                    width: 40,
                    height: 40,
                    padding: EdgeInsets.all(c == selected ? 4 : 3),
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      border: Border.all(color: c == selected ? cs.primary : Colors.transparent, width: 2.5),
                    ),
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: parseHexColor(c),
                        shape: BoxShape.circle,
                        border: Border.all(color: cs.onSurface.withValues(alpha: 0.14)),
                      ),
                      child: c == selected
                          ? Icon(Icons.check_rounded, size: 16, color: parseHexColor(c).computeLuminance() > 0.5 ? Colors.black87 : Colors.white)
                          : null,
                    ),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

class TemplatePicker extends StatelessWidget {
  const TemplatePicker({super.key, required this.selected, required this.onSelect, this.paperColor = '#FFFFFF'});
  final String selected, paperColor;
  final ValueChanged<String> onSelect;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return SizedBox(
      height: 136,
      child: ListView(
        scrollDirection: Axis.horizontal,
        children: [
          for (final t in paperTemplates)
            Padding(
              padding: const EdgeInsets.only(right: Space.sm),
              child: Semantics(
                selected: t == selected,
                button: true,
                child: InkWell(
                  borderRadius: BorderRadius.circular(Radii.sm),
                  onTap: () => onSelect(t),
                  child: Column(
                    children: [
                      AnimatedContainer(
                        duration: Motion.fast,
                        curve: Motion.curve,
                        width: 68,
                        height: 96,
                        margin: const EdgeInsets.only(top: 4),
                        transform: Matrix4.translationValues(0, t == selected ? -4 : 0, 0),
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(Radii.xs),
                          border: Border.all(color: t == selected ? cs.primary : cs.outlineVariant, width: t == selected ? 2.5 : 1),
                          boxShadow: t == selected ? context.palette.lift(0.8) : null,
                        ),
                        clipBehavior: Clip.antiAlias,
                        child: TemplatePreview(template: t, color: paperColor),
                      ),
                      const SizedBox(height: Space.xs),
                      SizedBox(
                        width: 76,
                        child: Text(
                          context.s.tr('paper_$t'),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          textAlign: TextAlign.center,
                          style: Theme.of(context).textTheme.labelMedium?.copyWith(
                            fontWeight: t == selected ? FontWeight.w700 : FontWeight.w500,
                            color: t == selected ? cs.primary : cs.onSurfaceVariant,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class SizePicker extends StatelessWidget {
  const SizePicker({super.key, required this.selected, required this.onSelect, this.allowInfinite = true});
  final String selected;
  final ValueChanged<String> onSelect;
  final bool allowInfinite;
  @override
  Widget build(BuildContext context) => Wrap(
    spacing: Space.sm,
    runSpacing: Space.sm,
    children: [
      for (final k in PaperSize.presets.keys)
        if (allowInfinite || k != 'infinite')
          ChoiceChip(label: Text(context.s.tr('size_$k')), selected: selected == k, onSelected: (_) => onSelect(k)),
    ],
  );
}

Future<NewNotebookResult?> showNewNotebookSheet(BuildContext context, {required List<String> subjects, String? subject, required String defaultTemplate, required String defaultSize}) {
  return showModalBottomSheet<NewNotebookResult>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (ctx) => _NewNotebookSheet(subjects: subjects, subject: subject ?? '', template: defaultTemplate, size: defaultSize),
  );
}

class _NewNotebookSheet extends StatefulWidget {
  const _NewNotebookSheet({required this.subjects, required this.subject, required this.template, required this.size});
  final List<String> subjects;
  final String subject, template, size;
  @override
  State<_NewNotebookSheet> createState() => _NewNotebookSheetState();
}

class _NewNotebookSheetState extends State<_NewNotebookSheet> {
  final _title = TextEditingController();
  late String subject = widget.subject, template = widget.template, size = widget.size;
  String cover = coverColors[DateTime.now().millisecond % coverColors.length];
  String paperColor = '#FFFFFF';

  @override
  void dispose() {
    _title.dispose();
    super.dispose();
  }

  void _create() {
    final s = context.s;
    Navigator.pop(
      context,
      NewNotebookResult(
        title: _title.text.trim().isEmpty ? s.tr('untitled') : _title.text.trim(),
        subject: subject,
        cover: cover,
        template: template,
        size: PaperSize.presets[size] ?? PaperSize.a4,
        paperColor: paperColor,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = context.s;
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(Space.xl, 0, Space.xl, Space.xl),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SheetTitle(s.tr('new_notebook'), padding: const EdgeInsets.only(bottom: Space.lg)),
            Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
              // Live preview of the notebook being created.
              SizedBox(
                width: 86,
                height: 118,
                child: ValueListenableBuilder<TextEditingValue>(
                  valueListenable: _title,
                  builder: (context, v, _) => TweenAnimationBuilder<Color?>(
                    tween: ColorTween(end: parseHexColor(cover)),
                    duration: Motion.medium,
                    builder: (context, color, _) =>
                        NotebookCover(color: color ?? parseHexColor(cover), title: v.text.trim().isEmpty ? s.tr('untitled') : v.text.trim()),
                  ),
                ),
              ),
              const SizedBox(width: Space.lg),
              Expanded(
                child: TextField(
                  controller: _title,
                  autofocus: true,
                  textCapitalization: TextCapitalization.sentences,
                  decoration: InputDecoration(labelText: s.tr('title_label'), hintText: s.tr('untitled')),
                  onSubmitted: (_) => _create(),
                ),
              ),
            ]),
            if (widget.subjects.isNotEmpty) ...[
              _sectionTitle(context, s.tr('subject')),
              Wrap(
                spacing: Space.sm,
                runSpacing: Space.sm,
                children: [
                  ChoiceChip(label: Text(s.tr('no_subject')), selected: subject.isEmpty, onSelected: (_) => setState(() => subject = '')),
                  for (final sub in widget.subjects) ChoiceChip(label: Text(sub), selected: subject == sub, onSelected: (_) => setState(() => subject = sub)),
                ],
              ),
            ],
            _sectionTitle(context, s.tr('cover')),
            ColorDots(colors: coverColors, selected: cover, onSelect: (c) => setState(() => cover = c), labelKey: 'cover'),
            _sectionTitle(context, s.tr('paper')),
            TemplatePicker(selected: template, paperColor: paperColor, onSelect: (t) => setState(() => template = t)),
            _sectionTitle(context, s.tr('paper_color')),
            ColorDots(colors: paperColors, selected: paperColor, onSelect: (c) => setState(() => paperColor = c), labelKey: 'paper_color'),
            _sectionTitle(context, s.tr('page_size')),
            SizePicker(selected: size, onSelect: (v) => setState(() => size = v)),
            const SizedBox(height: Space.xl),
            FilledButton.icon(
              style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52), shape: const RoundedRectangleBorder(borderRadius: Radii.dogEar)),
              onPressed: _create,
              icon: const Icon(Icons.add_rounded),
              label: Text(s.tr('create')),
            ),
          ],
        ),
      ),
    );
  }
}

class PaperChoice {
  const PaperChoice({this.template, this.color, this.size, this.applyAll = false});
  final String? template, color;
  final PaperSize? size;
  final bool applyAll;
}

Future<PaperChoice?> showPaperSheet(BuildContext context, Paper current, {bool hasBackground = false}) => showModalBottomSheet<PaperChoice>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  builder: (_) => _PaperSheet(current: current, hasBackground: hasBackground),
);

class _PaperSheet extends StatefulWidget {
  const _PaperSheet({required this.current, required this.hasBackground});
  final Paper current;
  final bool hasBackground;
  @override
  State<_PaperSheet> createState() => _PaperSheetState();
}

class _PaperSheetState extends State<_PaperSheet> {
  late String template = widget.current.template, color = widget.current.color;
  late String size = widget.current.size.presetName;
  bool applyAll = false;

  @override
  Widget build(BuildContext context) {
    final s = context.s;
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(Space.xl, 0, Space.xl, Space.xl),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SheetTitle(s.tr('paper'), padding: EdgeInsets.zero),
          _sectionTitle(context, s.tr('template')),
          TemplatePicker(selected: template, paperColor: color, onSelect: (t) => setState(() => template = t)),
          _sectionTitle(context, s.tr('paper_color')),
          ColorDots(colors: paperColors, selected: color, onSelect: (c) => setState(() => color = c), labelKey: 'paper_color'),
          if (!widget.hasBackground) ...[
            _sectionTitle(context, s.tr('page_size')),
            SizePicker(selected: size, onSelect: (v) => setState(() => size = v)),
          ],
          const SizedBox(height: Space.sm),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            value: applyAll,
            onChanged: (v) => setState(() => applyAll = v),
            title: Text(s.tr('apply_all_pages')),
          ),
          const SizedBox(height: Space.md),
          FilledButton(
            style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52), shape: const RoundedRectangleBorder(borderRadius: Radii.dogEar)),
            onPressed: () => Navigator.pop(
              context,
              PaperChoice(
                template: template,
                color: color,
                size: widget.hasBackground ? null : PaperSize.presets[size],
                applyAll: applyAll,
              ),
            ),
            child: Text(s.tr('apply')),
          ),
        ],
      ),
    );
  }
}
