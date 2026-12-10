import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:noemt_write/app_services.dart';
import 'package:noemt_write/data/library.dart';
import 'package:noemt_write/data/settings.dart';
import 'package:noemt_write/main.dart';
import 'package:noemt_write/theme.dart';
import 'package:noemt_write/ui/paper.dart';

import 'support/test_services.dart';
import 'support/widget_helpers.dart';

void main() {
  test('round-1 cover colours show as cloth, other colours pass through', () {
    expect(coverColorOf('#3157C8'), const Color(0xFF24427A));
    expect(coverColorOf('#3157c8'), const Color(0xFF24427A));
    expect(coverColorOf('#24427A'), const Color(0xFF24427A));
    expect(coverColorOf(null), const Color(0xFF5F6B78));
    for (final c in coverColors) {
      expect(coverColorOf(c).toARGB32() & 0xFFFFFF, int.parse(c.substring(1), radix: 16));
    }
  });

  test('themes are Material 3 Expressive with Roboto Flex and keep the palette', () {
    for (final t in [NoemtTheme.light(), NoemtTheme.dark(), NoemtTheme.paper()]) {
      expect(t.useMaterial3, isTrue);
      expect(t.extension<WritePalette>(), isNotNull);
      expect(t.textTheme.bodyLarge!.fontFamily, contains('RobotoFlex'));
    }
    expect(NoemtTheme.paper().extension<WritePalette>()!.paperDefault, '#F6F6F4');
    expect(NoemtTheme.paper().colorScheme.surface, isNot(NoemtTheme.light().colorScheme.surface));
  });

  for (final (w, h) in [(34.0, 46.0), (90.0, 124.0), (170.0, 240.0)]) {
    testWidgets('a favourite notebook cover renders at ${w.round()}dp', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: NoemtTheme.light(),
          home: Center(
            child: SizedBox(
              width: w,
              height: h,
              child: NotebookCover(color: coverColorOf('#24427A'), favorite: true, compact: w < 60),
            ),
          ),
        ),
      );
      expect(tester.takeException(), isNull);
      expect(find.byType(RibbonMark), findsOneWidget);
    });
  }

  testWidgets('section tabs switch the library filter and report selection', (tester) async {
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
    await tester.tap(find.widgetWithText(SectionTab, 'Favourites'));
    await settle(tester, rounds: 6);
    expect(find.text('Plain'), findsNothing);
    expect(find.text('Starred'), findsOneWidget);
    final tab = tester.widget<SectionTab>(find.widgetWithText(SectionTab, 'Favourites'));
    expect(tab.selected, isTrue);
    await tester.ensureVisible(find.widgetWithText(SectionTab, 'Trash'));
    await tester.pump();
    await tester.tap(find.widgetWithText(SectionTab, 'Trash'));
    await settle(tester, rounds: 6);
    expect(find.text('Trash is empty'), findsOneWidget);
  });
}
