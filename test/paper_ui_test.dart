import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:noemt_write/app_services.dart';
import 'package:noemt_write/data/settings.dart';
import 'package:noemt_write/main.dart';
import 'package:noemt_write/theme.dart';
import 'package:noemt_write/ui/paper.dart';

import 'support/test_services.dart';
import 'support/widget_helpers.dart';

void main() {
  test('subject colours are stable per name', () {
    expect(subjectColor('Mathematics'), subjectColor('Mathematics'));
    final colors = {for (final n in ['Math', 'Bio', 'Physics', 'History', 'Art', 'Music']) subjectColor(n)};
    expect(colors.length, greaterThan(2));
  });

  test('every theme carries the paper palette', () {
    for (final t in [NoemtTheme.light(), NoemtTheme.dark(), NoemtTheme.paper()]) {
      expect(t.extension<WritePalette>(), isNotNull);
      expect(t.textTheme.headlineSmall?.fontFamily, serifFamily);
    }
    expect(NoemtTheme.paper().extension<WritePalette>()!.paperDefault, '#FBF6EA');
  });

  for (final (w, h) in [(60.0, 84.0), (90.0, 124.0), (170.0, 240.0)]) {
    testWidgets('a notebook cover label fits at ${w.round()}dp and 2x text', (tester) async {
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await tester.pumpWidget(MaterialApp(
        theme: NoemtTheme.light(),
        home: Center(
          child: SizedBox(
            width: w,
            height: h,
            child: const NotebookCover(color: Color(0xFF3157C8), title: 'Linear algebra lecture notes and exercises', favorite: true),
          ),
        ),
      ));
      expect(tester.takeException(), isNull);
      expect(find.textContaining('Linear'), findsOneWidget);
    });
  }

  testWidgets('index tabs switch the library filter and report selection', (tester) async {
    final AppServices sv = (await tester.runAsync(() => testServices(settings: Settings.memory()..onboardingDone = true)))!;
    screen(tester, const Size(390, 844));
    await tester.runAsync(() async {
      final nb = await sv.library.createNotebook(title: 'Starred');
      nb.favorite = true;
      await sv.store.saveNotebook(nb);
      await sv.library.createNotebook(title: 'Plain');
    });
    await tester.pumpWidget(WriteApp(loader: () async => sv));
    await settle(tester);
    expect(find.text('Plain'), findsOneWidget);
    await tester.tap(find.widgetWithText(IndexTab, 'Favourites'));
    await settle(tester, rounds: 6);
    expect(find.text('Plain'), findsNothing);
    expect(find.text('Starred'), findsOneWidget);
    final tab = tester.widget<IndexTab>(find.widgetWithText(IndexTab, 'Favourites'));
    expect(tab.selected, isTrue);
    await tester.ensureVisible(find.widgetWithText(IndexTab, 'Trash'));
    await tester.pump();
    await tester.tap(find.widgetWithText(IndexTab, 'Trash'));
    await settle(tester, rounds: 6);
    expect(find.text('Trash is empty'), findsOneWidget);
  });
}
