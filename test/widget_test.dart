import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noemt_write/main.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('opens an offline page and displays accessible tools', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(const WriteApp());
    await tester.pumpAndSettle();
    expect(find.text('noemt Write'), findsOneWidget);
    expect(find.byTooltip('Pen'), findsOneWidget);
    expect(find.byTooltip('Eraser'), findsOneWidget);
    expect(find.byType(CustomPaint), findsWidgets);
    expect(find.bySemanticsLabel('Handwriting canvas'), findsOneWidget);
    expect(find.text('1 / 1'), findsOneWidget);
    await tester.tap(find.byTooltip('Add page'));
    await tester.pumpAndSettle();
    expect(find.text('2 / 2'), findsOneWidget);
    expect(find.byTooltip('Previous page'), findsOneWidget);
    expect(find.byTooltip('Next page'), findsOneWidget);
  });
}
