import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:noemt_write/app_services.dart';
import 'package:noemt_write/data/sample.dart';
import 'package:noemt_write/l10n/app_strings.dart';
import 'package:noemt_write/main.dart';
import 'package:noemt_write/ui/editor_screen.dart';
import 'package:noemt_write/ui/login_screen.dart';
import 'package:noemt_write/ui/settings_screen.dart';

import 'support/test_services.dart';
import 'support/widget_helpers.dart';

void main() {
  late AppServices sv;

  setUp(() async {
    sv = await testServices();
    sv.settings.onboardingDone = true;
  });

  Future<void> boot(WidgetTester tester) async {
    await tester.pumpWidget(WriteApp(loader: () async => sv));
    await settle(tester);
  }

  for (final (name, size, scale) in [
    ('phone 320dp at 2x text', const Size(320, 640), 2.0),
    ('phone landscape', const Size(780, 360), 1.0),
    ('tablet split view', const Size(1280, 800), 1.0),
  ]) {
    testWidgets('library and editor render without overflow: $name', (tester) async {
      screen(tester, size, textScale: scale);
      await tester.runAsync(() => createSampleNotebook(sv.library, const AppStrings('en')));
      await boot(tester);
      expect(find.text('Welcome to noemt Write'), findsWidgets);
      final title = find.text('Welcome to noemt Write').first;
      await tester.ensureVisible(title);
      await tester.pump();
      await tester.tap(title);
      await settle(tester, rounds: 16);
      expect(find.byType(EditorScreen), findsOneWidget);
      expect(find.bySemanticsLabel(RegExp('Handwriting canvas, page 1 of 1')), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('settings and sign-in fit a 320dp screen at 2x text', (tester) async {
    screen(tester, const Size(320, 640), textScale: 2);
    sv.account.session = null;
    await boot(tester);
    final nav = tester.state<NavigatorState>(find.byType(Navigator).first);
    nav.push(MaterialPageRoute<void>(builder: (_) => const SettingsScreen()));
    await settle(tester);
    expect(find.text('Settings'), findsOneWidget);
    await tester.drag(find.byType(ListView).last, const Offset(0, -3000));
    await settle(tester, rounds: 4);
    nav.push(MaterialPageRoute<void>(builder: (_) => const LoginScreen()));
    await settle(tester);
    expect(find.byKey(const ValueKey('email')), findsOneWidget);
    await tester.ensureVisible(find.widgetWithText(FilledButton, 'Sign in'));
    await tester.pump();
    await tester.tap(find.widgetWithText(FilledButton, 'Sign in'));
    await settle(tester, rounds: 3);
    expect(find.text('Enter your email and password.'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a stylus stroke is drawn, saved, undone and redone', (tester) async {
    screen(tester, const Size(1280, 800));
    final nb = (await tester.runAsync(() => sv.library.createNotebook(title: 'Draw')))!;
    await boot(tester);
    await tester.tap(find.text('Draw').first);
    await settle(tester, rounds: 16);
    final canvas = find.bySemanticsLabel(RegExp('Handwriting canvas'));
    final center = tester.getCenter(canvas);
    final g = await tester.createGesture(kind: PointerDeviceKind.stylus);
    await g.down(center);
    for (var i = 1; i <= 12; i++) {
      await g.moveTo(center + Offset(i * 8.0, i * 3.0));
      await tester.pump(const Duration(milliseconds: 8));
    }
    await g.up();
    await settle(tester, rounds: 14);
    var page = await tester.runAsync(() => sv.store.loadPage(nb.pageOrder.first));
    expect(page!.strokes, hasLength(1));
    expect(page.strokes.single.tool, 'pen');
    expect(page.strokes.single.points.length, greaterThan(5));
    await tester.tap(find.byTooltip('Undo').first);
    await settle(tester, rounds: 14);
    page = await tester.runAsync(() => sv.store.loadPage(nb.pageOrder.first));
    expect(page!.strokes, isEmpty);
    await tester.tap(find.byTooltip('Redo').first);
    await settle(tester, rounds: 14);
    page = await tester.runAsync(() => sv.store.loadPage(nb.pageOrder.first));
    expect(page!.strokes, hasLength(1));
  });

  testWidgets('a finger does not draw while finger drawing is off', (tester) async {
    screen(tester, const Size(1280, 800));
    final nb = (await tester.runAsync(() => sv.library.createNotebook(title: 'Palm')))!;
    await boot(tester);
    await tester.tap(find.text('Palm').first);
    await settle(tester, rounds: 16);
    final center = tester.getCenter(find.bySemanticsLabel(RegExp('Handwriting canvas')));
    final g = await tester.createGesture(kind: PointerDeviceKind.touch);
    await g.down(center);
    for (var i = 1; i <= 12; i++) {
      await g.moveTo(center + Offset(i * 8.0, i * 3.0));
      await tester.pump(const Duration(milliseconds: 16));
    }
    await g.up();
    await settle(tester, rounds: 14);
    final page = await tester.runAsync(() => sv.store.loadPage(nb.pageOrder.first));
    expect(page!.strokes, isEmpty);
  });
}
