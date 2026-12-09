import 'dart:io';
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:noemt_write/data/settings.dart';
import 'package:noemt_write/editor/tools.dart';
import 'package:noemt_write/ink/model.dart';
import 'package:noemt_write/l10n/app_strings.dart';
import 'package:noemt_write/recognition/recognizer.dart';
import 'package:noemt_write/sync/sync_engine.dart';

void main() {
  test('English and German have exactly the same keys', () {
    final en = AppStrings.en.keys.toSet(), de = AppStrings.de.keys.toSet();
    expect(en.difference(de), isEmpty, reason: 'missing in German');
    expect(de.difference(en), isEmpty, reason: 'missing in English');
  });

  test('placeholders match between languages', () {
    final ph = RegExp(r'\{(\w+)\}');
    for (final k in AppStrings.en.keys) {
      final a = ph.allMatches(AppStrings.en[k]!).map((m) => m[1]).toSet();
      final b = ph.allMatches(AppStrings.de[k]!).map((m) => m[1]).toSet();
      expect(b, a, reason: k);
    }
  });

  test('every literal key used in lib/ exists', () {
    final keys = AppStrings.en.keys.toSet();
    final used = <String>{};
    final literal = RegExp(r"""\btr\(\s*'([a-z0-9_.]+)'""");
    final ternary = RegExp(r"""\btr\([^()']*\?\s*'([a-z0-9_]+)'\s*:\s*'([a-z0-9_]+)'""");
    for (final f in Directory('lib').listSync(recursive: true).whereType<File>().where((f) => f.path.endsWith('.dart'))) {
      final src = f.readAsStringSync();
      for (final m in literal.allMatches(src)) {
        used.add(m[1]!);
      }
      for (final m in ternary.allMatches(src)) {
        used
          ..add(m[1]!)
          ..add(m[2]!);
      }
    }
    expect(used.length, greaterThan(150));
    expect(used.difference(keys), isEmpty);
  });

  test('dynamic key families are complete', () {
    final keys = AppStrings.en.keys.toSet();
    final dynamicKeys = [
      for (final t in EditorTool.values) t.labelKey,
      for (final s in SyncStatus.values) 'sync_${s.name}',
      for (final t in paperTemplates) 'paper_$t',
      for (final k in PaperSize.presets.keys) 'size_$k',
      for (final p in PalmSensitivity.values) 'palm_${p.name}',
      for (final a in PenAction.values) 'action_${a.name}',
      for (final t in AppThemeMode.values) 'theme_${t.name}',
      for (final m in ModelState.values) 'model_${m.name}',
      for (final l in recognitionModels.keys) 'lang_$l',
      for (final i in ['write', 'input', 'sync']) ...['onb_${i}_title', 'onb_${i}_text'],
    ];
    expect(dynamicKeys.where((k) => !keys.contains(k)), isEmpty);
  });

  test('plural .one forms and placeholders', () {
    const en = AppStrings('en'), de = AppStrings('de');
    expect(en.tr('pages_count', {'count': 1}), '1 page');
    expect(en.tr('pages_count', {'count': 3}), '3 pages');
    expect(de.tr('pages_count', {'count': 1}), '1 Seite');
    expect(de.tr('page_moved', {'title': 'Mathe'}), 'Seite nach „Mathe“ verschoben');
    expect(en.tr('no_such_key'), 'no_such_key');
  });

  test('language follows the account, then the device', () {
    expect(resolveAppLanguage('de-DE', platformLocale: const Locale('en')), 'de');
    expect(resolveAppLanguage('en', platformLocale: const Locale('de')), 'en');
    expect(resolveAppLanguage(null, platformLocale: const Locale('de', 'AT')), 'de');
    expect(resolveAppLanguage('fr', platformLocale: const Locale('fr')), 'en');
  });
}
