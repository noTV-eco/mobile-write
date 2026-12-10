import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:noemt_m3e/noemt_m3e.dart';

AccountThemeController _controller({http.Client? client, MemoryThemeCache? cache, Map<String, String>? headers}) =>
    AccountThemeController(
      headers: () => headers,
      httpClient: client,
      cache: cache ?? MemoryThemeCache(),
      useDynamicColor: false,
      fallbackSeed: const Color(0xFFD23A1C),
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('AccountTheme', () {
    test('parses the server object and round-trips', () {
      final t = AccountTheme.fromJson({
        'scheme': 'vibrant', 'seed': '#00897B', 'mode': 'dark', 'contrast': 'high', 'scale': 'large', 'updatedAt': 42,
      })!;
      expect(t.scheme, 'vibrant');
      expect(hexOfColor(t.seed), '#00897b');
      expect(t.themeMode, ThemeMode.dark);
      expect(t.variant, DynamicSchemeVariant.vibrant);
      expect(t.contrastLevel, 1.0);
      expect(AccountTheme.fromJson(t.toJson()), t);
    });

    test('unknown values fall back per field, junk is null', () {
      final t = AccountTheme.fromJson({'scheme': 'neon', 'seed': 'red', 'mode': 'auto', 'scale': 'huge'})!;
      expect(t.scheme, 'tonal-spot');
      expect(t.seed, AccountTheme.fallback.seed);
      expect(t.scale, 'default');
      expect(AccountTheme.fromJson('x'), isNull);
      expect(AccountTheme.fromJson(null), isNull);
    });

    test('scale factor is relative to the default size', () {
      expect(const AccountTheme(scale: 'default').scaleFactor, closeTo(1, 1e-9));
      expect(const AccountTheme(scale: 'compact').scaleFactor, lessThan(1));
      expect(const AccountTheme(scale: 'xlarge').scaleFactor, closeTo(1.444, 0.01));
    });

    test('scheme list matches the account service', () {
      expect(kM3eSchemes.length, 9);
      expect(kM3eScales, ['compact', 'default', 'comfortable', 'large', 'xlarge']);
    });
  });

  group('theme builder', () {
    test('builds every scheme x mode x contrast with M3', () {
      for (final s in kM3eSchemes) {
        for (final c in kM3eContrasts) {
          for (final b in Brightness.values) {
            final th = NoemtM3e.theme(AccountTheme(scheme: s, contrast: c), b);
            expect(th.useMaterial3, isTrue);
            expect(th.colorScheme.brightness, b);
          }
        }
      }
    });

    test('high contrast separates text from surface more', () {
      double ratio(Color a, Color b) {
        final la = a.computeLuminance(), lb = b.computeLuminance();
        return (la > lb ? la + 0.05 : lb + 0.05) / (la > lb ? lb + 0.05 : la + 0.05);
      }

      final std = NoemtM3e.scheme(const AccountTheme(), Brightness.light);
      final hi = NoemtM3e.scheme(const AccountTheme(contrast: 'high'), Brightness.light);
      expect(ratio(hi.onSurfaceVariant, hi.surface), greaterThan(ratio(std.onSurfaceVariant, std.surface)));
    });

    test('segment corners: large outside, small inside', () {
      final first = M3eShape.segment(0, 3);
      final mid = M3eShape.segment(1, 3);
      expect(first.topLeft.x, M3eShape.large);
      expect(first.bottomLeft.x, M3eShape.segmentInner);
      expect(mid.topLeft.x, M3eShape.segmentInner);
      expect(M3eShape.segment(0, 1).bottomLeft.x, M3eShape.large);
    });

    test('spring curve starts at 0, ends at 1 and overshoots for spatial', () {
      final c = M3eMotion.fastSpatialCurve;
      expect(c.transform(0), 0);
      expect(c.transform(1), 1);
      var peak = 0.0;
      for (var i = 1; i < 100; i++) {
        peak = peak < c.transform(i / 100) ? c.transform(i / 100) : peak;
      }
      expect(peak, greaterThan(1.0));
    });

    test('window size classes', () {
      expect(WindowSize.ofWidth(390), WindowSize.compact);
      expect(WindowSize.ofWidth(700), WindowSize.medium);
      expect(WindowSize.ofWidth(1000), WindowSize.expanded);
      expect(WindowSize.ofWidth(1300), WindowSize.large);
    });
  });

  group('controller', () {
    test('fallback seed until the account has a theme', () async {
      final c = _controller();
      await c.start();
      expect(c.effective.seed, const Color(0xFFD23A1C));
      c.handleEvent({'type': 'theme', 'payload': {'theme': {'scheme': 'expressive', 'seed': '#6750a4', 'updatedAt': 5}}});
      expect(c.effective.scheme, 'expressive');
      expect(hexOfColor(c.effective.seed), '#6750a4');
    });

    test('older pushes never roll a newer theme back; cache persists', () async {
      final cache = MemoryThemeCache();
      final c = _controller(cache: cache);
      await c.start();
      c.handleEvent({'type': 'hello', 'epoch': 'e', 'seq': 3, 'snapshot': {'theme': {'scheme': 'neutral', 'updatedAt': 10}}});
      c.handleEvent({'type': 'theme', 'payload': {'theme': {'scheme': 'rainbow', 'updatedAt': 9}}});
      expect(c.effective.scheme, 'neutral');
      await Future<void>.delayed(Duration.zero);
      expect(jsonDecode(cache.value!)['scheme'], 'neutral');
      final c2 = _controller(cache: cache);
      await c2.start();
      expect(c2.effective.scheme, 'neutral');
    });

    test('language and revoked session events are forwarded', () async {
      String? lang;
      var out = false;
      final c = AccountThemeController(
        headers: () => null,
        cache: MemoryThemeCache(),
        useDynamicColor: false,
        onLanguage: (l) => lang = l,
        onSignedOut: () => out = true,
      );
      c.handleEvent({'type': 'language', 'payload': {'language': 'en'}});
      c.handleEvent({'type': 'session', 'payload': {'state': 'revoked'}});
      expect(lang, 'en');
      expect(out, isTrue);
    });

    test('refresh and update talk to /sso/theme with the session headers', () async {
      final seen = <String>[];
      final client = MockClient((req) async {
        seen.add('${req.method} ${req.url.path} ${req.headers['Cookie']}');
        if (req.method == 'GET') {
          return http.Response(jsonEncode({'theme': {'scheme': 'content', 'seed': '#3b7d23', 'updatedAt': 100}}), 200);
        }
        final body = jsonDecode(req.body) as Map;
        expect(req.headers['Origin'], isNotNull);
        return http.Response(jsonEncode({'theme': body}), 200);
      });
      final c = _controller(client: client, headers: {'Cookie': 'noemt_sso=abc'});
      await c.start();
      await c.refresh();
      expect(c.effective.scheme, 'content');
      final ok = await c.update(c.effective.copyWith(mode: 'dark'));
      expect(ok, isTrue);
      expect(c.effective.mode, 'dark');
      expect(c.effective.updatedAt, greaterThan(100));
      expect(seen, ['GET /sso/theme noemt_sso=abc', 'PUT /sso/theme noemt_sso=abc']);
    });

    test('a 409 adopts the newer server theme', () async {
      final client = MockClient((req) async =>
          http.Response(jsonEncode({'theme': {'scheme': 'fidelity', 'updatedAt': 9999999999999}}), 409));
      final c = _controller(client: client, headers: {'Cookie': 'noemt_sso=abc'});
      await c.start();
      final ok = await c.update(const AccountTheme(scheme: 'vibrant'));
      expect(ok, isFalse);
      expect(c.effective.scheme, 'fidelity');
    });
  });

  test('strings exist in German and English', () {
    expect(kM3eStringsDe.keys.toSet(), kM3eStringsEn.keys.toSet());
    for (final s in kM3eSchemes) {
      expect(kM3eStringsEn.containsKey('scheme_$s'), isTrue, reason: s);
    }
    for (final p in kM3ePresets.keys) {
      expect(kM3eStringsDe.containsKey('preset_$p'), isTrue, reason: p);
    }
  });

  group('widgets', () {
    Widget host(Widget child, {Size size = const Size(390, 800), Locale locale = const Locale('en')}) {
      final c = _controller();
      return AccountThemeBuilder(
        controller: c,
        builder: (context, light, dark, mode) => MediaQuery(
          data: MediaQueryData(size: size),
          child: MaterialApp(
            theme: light,
            darkTheme: dark,
            themeMode: mode,
            locale: locale,
            supportedLocales: const [Locale('en'), Locale('de')],
            localizationsDelegates: GlobalMaterialLocalizations.delegates,
            builder: M3eScale.wrap,
            home: child,
          ),
        ),
      );
    }

    testWidgets('state views show text and retry', (tester) async {
      var tapped = 0;
      await tester.pumpWidget(host(Scaffold(body: M3eStateView(kind: M3eStateKind.error, message: 'boom', onAction: () => tapped++))));
      expect(find.text('Something went wrong'), findsOneWidget);
      await tester.tap(find.text('Try again'));
      expect(tapped, 1);
      await tester.pumpWidget(host(const Scaffold(body: M3eStateView.loading())));
      expect(find.byType(M3eLoadingIndicator), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 500));
    });

    testWidgets('navigation scaffold: bar on phones, rail on tablets', (tester) async {
      const dests = [
        M3eDestination(icon: Icons.home_outlined, selectedIcon: Icons.home_rounded, label: 'Home'),
        M3eDestination(icon: Icons.search_outlined, selectedIcon: Icons.search_rounded, label: 'Search'),
      ];
      Widget nav() => M3eNavigationScaffold(destinations: dests, selectedIndex: 0, onSelected: (_) {}, body: const SizedBox());
      tester.view.physicalSize = const Size(390, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(host(nav()));
      expect(find.byType(NavigationBar), findsOneWidget);
      tester.view.physicalSize = const Size(1000, 800);
      await tester.pumpWidget(host(nav(), size: const Size(1000, 800)));
      await tester.pumpAndSettle();
      expect(find.byType(NavigationRail), findsOneWidget);
    });

    testWidgets('appearance sheet lists styles and modes in German', (tester) async {
      tester.view.physicalSize = const Size(400, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(host(const Scaffold(body: AppearanceSheet()), locale: const Locale('de')));
      await tester.pumpAndSettle();
      expect(find.text('Darstellung'), findsOneWidget);
      expect(find.text('Automatisch'), findsOneWidget);
      expect(find.text('Kontrast'), findsOneWidget);
    });

    testWidgets('shape avatar paints a cookie', (tester) async {
      await tester.pumpWidget(host(const Scaffold(body: Center(child: M3eShapeAvatar(label: 'Ada')))));
      expect(find.text('A'), findsOneWidget);
    });
  });
}
