// Bottom sheets: new notebook, paper (template/size/colour), cover picker.
import 'package:material_ui/material_ui.dart';

import '../data/library.dart';
import '../ink/model.dart';
import '../l10n/l10n.dart';
import '../theme.dart';
import 'thumbnails.dart';

const paperColors = ['#FFFFFF', '#FBF6EA', '#FFF8D6', '#EEF4FB', '#F1F7EE', '#2B2D33', '#151619'];

class NewNotebookResult {
  const NewNotebookResult({required this.title, required this.subject, required this.cover, required this.template, required this.size, required this.paperColor});
  final String title, subject, cover, template, paperColor;
  final PaperSize size;
}

Widget _sectionTitle(BuildContext context, String text) => Padding(
  padding: const EdgeInsets.fromLTRB(0, Space.lg, 0, Space.sm),
  child: Text(text, style: Theme.of(context).textTheme.titleSmall),
);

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
      spacing: Space.xs,
      runSpacing: Space.xs,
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
                    width: c == selected ? 36 : 30,
                    height: c == selected ? 36 : 30,
                    decoration: BoxDecoration(
                      color: parseHexColor(c),
                      shape: BoxShape.circle,
                      border: Border.all(color: c == selected ? cs.primary : cs.outlineVariant, width: c == selected ? 3 : 1),
                    ),
                    child: c == selected ? Icon(Icons.check_rounded, size: 18, color: parseHexColor(c).computeLuminance() > 0.5 ? Colors.black87 : Colors.white) : null,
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
      height: 132,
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
                        width: 68,
                        height: 96,
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(Radii.xs),
                          border: Border.all(color: t == selected ? cs.primary : cs.outlineVariant, width: t == selected ? 2.5 : 1),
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
                          style: Theme.of(context).textTheme.labelSmall?.copyWith(fontWeight: t == selected ? FontWeight.w700 : null),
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
            Text(s.tr('new_notebook'), style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: Space.lg),
            TextField(
              controller: _title,
              autofocus: true,
              textCapitalization: TextCapitalization.sentences,
              decoration: InputDecoration(labelText: s.tr('title_label'), hintText: s.tr('untitled')),
              onSubmitted: (_) => _create(),
            ),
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
            FilledButton.icon(onPressed: _create, icon: const Icon(Icons.add_rounded), label: Text(s.tr('create'))),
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
          Text(s.tr('paper'), style: Theme.of(context).textTheme.titleLarge),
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
