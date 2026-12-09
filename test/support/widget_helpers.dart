import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// Pumps frames while real async work (SQLite, files) completes.
Future<void> settle(WidgetTester tester, {int rounds = 12}) async {
  for (var i = 0; i < rounds; i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
    await tester.pump(const Duration(milliseconds: 100));
  }
}

/// Sets the logical screen size (dp) and text scale for the test.
void screen(WidgetTester tester, Size dp, {double textScale = 1}) {
  tester.view.physicalSize = dp * 2;
  tester.view.devicePixelRatio = 2;
  tester.platformDispatcher.textScaleFactorTestValue = textScale;
  addTearDown(tester.view.reset);
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  mockPenChannel(tester);
}

/// The pen event channel has no platform side in tests.
void mockPenChannel(WidgetTester tester) {
  tester.binding.defaultBinaryMessenger.setMockStreamHandler(
    const EventChannel('dev.noemt.write/pen_events'),
    MockStreamHandler.inline(onListen: (_, _) {}),
  );
}
