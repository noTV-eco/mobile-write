import 'package:flutter_test/flutter_test.dart';
import 'package:noemt_write/ink/ink.dart';
import 'package:noemt_write/l10n/app_strings.dart';

InkStroke stroke([String id = 's']) => InkStroke(
  id: id,
  tool: 'pen',
  color: '#202124',
  alpha: 1,
  width: 4,
  points: [const InkPoint(0, 0, .5, 0, 0), const InkPoint(100, 0, .8, .2, 10)],
  ts: 123,
);
void main() {
  test('gzip page round-trips the Ink v1 stroke', () {
    final page = InkPage(id: 'page', notebookId: 'book', strokes: [stroke()]);
    final copy = InkPage.decode(page.encode());
    expect(copy.id, 'page');
    expect(copy.notebookId, 'book');
    expect(copy.strokes.single.toJson(), stroke().toJson());
  });
  test('paper template survives an Ink v1 round trip', () {
    final page = InkPage(id: 'page', notebookId: 'book', template: 'dotted');
    expect(InkPage.decode(page.encode()).template, 'dotted');
  });
  test('point validation rejects invalid pressure and nonintegral time', () {
    expect(() => InkPoint.fromJson([0, 0, 2, 0, 0]), throwsFormatException);
    expect(() => InkPoint.fromJson([0, 0, .5, 0, 1.5]), throwsFormatException);
  });
  test('stroke validation rejects unsupported tools', () {
    final json = stroke().toJson()..['t'] = 'unknown';
    expect(() => InkStroke.fromJson(json), throwsFormatException);
  });
  test('eraser hits segment interior and respects distance', () {
    expect(strokeHits(stroke(), const Offset(50, 5), 4), isTrue);
    expect(strokeHits(stroke(), const Offset(50, 7), 4), isFalse);
    expect(strokeHits(stroke(), const Offset(150, 0), 4), isFalse);
  });
  test('history supports undo, redo, and discards redo on edit', () {
    final history = InkHistory();
    final a = stroke('a'), b = stroke('b');
    history.checkpoint([]);
    history.checkpoint([a]);
    expect(history.undo([a, b]), [a]);
    expect(history.undo([a]), isEmpty);
    expect(history.redo([]), [a]);
    history.checkpoint([a]);
    expect(history.redo([a, b]), isNull);
  });
  test(
    'translations have equal keys',
    () => expect(AppStrings.en.keys.toSet(), AppStrings.de.keys.toSet()),
  );
}
