import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:noemt_write/app_services.dart';
import 'package:noemt_write/main.dart';

import 'support/test_services.dart';

/// Pumps frames while real async work (SQLite, files) completes.
Future<void> settle(WidgetTester tester, {int rounds = 12}) async {
  for (var i = 0; i < rounds; i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
    await tester.pump(const Duration(milliseconds: 100));
  }
}

void main() {
  late AppServices sv;

  setUp(() async {
    sv = await testServices();
  });

  testWidgets('first launch: onboarding creates the sample notebook and opens the library', (tester) async {
    tester.view.physicalSize = const Size(1080, 2200);
    tester.view.devicePixelRatio = 2.6;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(WriteApp(loader: () async => sv));
    await settle(tester);
    expect(find.text('Write like on paper'), findsOneWidget);
    await tester.tap(find.text('Next'));
    await settle(tester);
    await tester.tap(find.text('Next'));
    await settle(tester);
    await tester.tap(find.text('Get started'));
    await settle(tester, rounds: 20);
    expect(sv.settings.onboardingDone, isTrue);
    expect(find.text('Welcome to noemt Write'), findsWidgets);
    final nbs = await tester.runAsync(() => sv.store.notebooks());
    expect(nbs, hasLength(1));
  });

  testWidgets('skip leaves an empty library with a create action', (tester) async {
    await tester.pumpWidget(WriteApp(loader: () async => sv));
    await settle(tester);
    await tester.tap(find.text('Skip'));
    await settle(tester);
    expect(find.text('No notebooks yet'), findsOneWidget);
  });

  testWidgets('a failing loader shows a retry state', (tester) async {
    var calls = 0;
    await tester.pumpWidget(WriteApp(loader: () async {
      calls++;
      throw StateError('disk');
    }));
    await settle(tester, rounds: 3);
    expect(find.text('Something went wrong'), findsOneWidget);
    await tester.tap(find.text('Try again'));
    await settle(tester, rounds: 3);
    expect(calls, 2);
  });
}
