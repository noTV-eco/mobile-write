import 'package:flutter_test/flutter_test.dart';
import 'package:noemt_write/l10n/app_strings.dart';

void main() {
  test('Russian covers the English catalog and preserves parameters', () {
    const source = AppStrings.en;
    const translated = AppStrings.ru;
    expect(translated.keys, unorderedEquals(source.keys));
    final parameter = RegExp(r'\{\w+\}');
    for (final entry in source.entries) {
      final value = translated[entry.key]!;
      expect(value.trim(), isNotEmpty, reason: entry.key);
      expect(parameter.allMatches(value).map((m) => m[0]),
          unorderedEquals(parameter.allMatches(entry.value).map((m) => m[0])),
          reason: entry.key);
    }
  });
}
