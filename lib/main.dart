import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:noemt_m3e/noemt_m3e.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'app_services.dart';
import 'data/local_store.dart';
import 'data/notebook.dart';
import 'data/sample.dart';
import 'data/settings.dart';
import 'l10n/app_strings.dart';
import 'l10n/l10n.dart';
import 'theme.dart';
import 'ui/brand.dart';
import 'ui/editor_screen.dart';
import 'ui/library_screen.dart';
import 'ui/state_views.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const WriteApp());
}

/// Opens the on-device store and settings (overridable in tests).
typedef ServicesLoader = Future<AppServices> Function();

Future<AppServices> loadServices() async {
  final docs = await getApplicationSupportDirectory();
  final store = await LocalStore.open(dir: Directory(p.join(docs.path, 'write')));
  final settings = await Settings.load();
  final sv = AppServices(store: store, settings: settings);
  unawaited(sv.init());
  return sv;
}

class WriteApp extends StatefulWidget {
  const WriteApp({super.key, this.loader = loadServices});
  final ServicesLoader loader;

  @override
  State<WriteApp> createState() => _WriteAppState();
}

class _WriteAppState extends State<WriteApp> {
  AppServices? _sv;
  Object? _error;
  bool? _themeSignedIn;
  late final AccountThemeController _theme = AccountThemeController(
    headers: () => ssoCookieHeaders(_sv?.account.sso.cookie),
    fallbackSeed: NoemtTheme.accentSeed,
  );

  @override
  void initState() {
    super.initState();
    _theme.start();
    _load();
  }

  Future<void> _load() async {
    setState(() => _error = null);
    try {
      final sv = await widget.loader();
      if (mounted) {
        setState(() => _sv = sv);
        sv.account.addListener(_syncTheme);
        _syncTheme();
      }
    } catch (e) {
      if (mounted) setState(() => _error = e);
    }
  }

  /// Follow the account theme while signed in (Write also works without an account).
  void _syncTheme() {
    final signedIn = _sv?.account.signedIn == true;
    if (signedIn == _themeSignedIn) return;
    _themeSignedIn = signedIn;
    signedIn ? _theme.connect() : _theme.disconnect();
  }

  @override
  void dispose() {
    _sv?.account.removeListener(_syncTheme);
    _theme.dispose();
    // After the subtree (editor, players) has released the services.
    final sv = _sv;
    if (sv != null) scheduleMicrotask(sv.dispose);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final sv = _sv;
    Widget app(ThemeMode mode, ThemeData light, String? accountLang, Widget home) {
      final strings = AppStrings.forSessionLanguage(accountLang);
      return MaterialApp(
        title: 'noTV Write',
        debugShowCheckedModeBanner: false,
        theme: light,
        darkTheme: NoemtTheme.dark(_theme.effective),
        themeMode: mode,
        locale: Locale(strings.lang),
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        supportedLocales: const [Locale('en'), Locale('de'), Locale('ru')],
        builder: (context, child) => L10n(strings: strings, child: M3eScale.wrap(context, child)),
        home: home,
      );
    }

    if (sv == null) {
      final s = AppStrings.forSessionLanguage(null);
      return app(
        _theme.themeMode,
        NoemtTheme.light(_theme.effective),
        null,
        _error == null
            ? BrandSplash(label: s.tr('loading'))
            : Scaffold(
                body: StatusView(
                  icon: Icons.error_outline_rounded,
                  title: s.tr('error_title'),
                  message: s.tr('error_load_failed'),
                  actionLabel: s.tr('retry'),
                  actionIcon: Icons.refresh_rounded,
                  onAction: _load,
                ),
              ),
      );
    }
    return Services(
      services: sv,
      child: AccountThemeScope(
        controller: _theme,
        child: ListenableBuilder(
        listenable: Listenable.merge([sv.settings, sv.account, _theme]),
        builder: (context, _) {
          final t = sv.settings.theme;
          final account = _theme.effective;
          // "System" follows the account's light/dark/auto; light, dark and paper are this device's choice.
          final mode = switch (t) {
            AppThemeMode.system => account.themeMode,
            AppThemeMode.dark => ThemeMode.dark,
            _ => ThemeMode.light,
          };
          final light = t == AppThemeMode.paper ? NoemtTheme.paper(account) : NoemtTheme.light(account);
          return app(
            mode,
            light,
            sv.account.session?.language,
            sv.settings.onboardingDone ? const HomeShell() : const OnboardingScreen(),
          );
        },
        ),
      ),
    );
  }
}

/// Library + editor. Split pane on wide screens, push navigation on phones.
class HomeShell extends StatefulWidget {
  const HomeShell({super.key});

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  Notebook? _open;

  void _openNotebook(Notebook nb, bool split) {
    if (split) {
      setState(() => _open = nb);
    } else {
      Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => EditorScreen(notebook: nb)));
    }
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, box) {
        final split = box.maxWidth >= Breakpoints.split;
        final library = LibraryScreen(
          embedded: split,
          selectedId: split ? _open?.id : null,
          onOpen: (nb) => _openNotebook(nb, split),
        );
        if (!split) return library;
        final cs = Theme.of(context).colorScheme;
        return Row(children: [
          SizedBox(width: (box.maxWidth * 0.34).clamp(320.0, 440.0), child: library),
          VerticalDivider(width: 1, color: cs.outlineVariant),
          Expanded(
            child: AnimatedSwitcher(
              duration: Motion.medium,
              child: _open == null
                  ? Scaffold(
                      key: const ValueKey('none'),
                      backgroundColor: context.desk,
                      body: StatusView(
                        icon: Icons.menu_book_outlined,
                        title: context.s.tr('pick_notebook'),
                        message: context.s.tr('pick_notebook_hint'),
                      ),
                    )
                  : EditorScreen(
                      key: ValueKey(_open!.id),
                      notebook: _open!,
                      embedded: true,
                      onClose: () => setState(() => _open = null),
                    ),
            ),
          ),
        ]);
      },
    );
  }
}

/// Three short pages on first launch, then a sample notebook is created.
class OnboardingScreen extends StatefulWidget {
  const OnboardingScreen({super.key});

  @override
  State<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends State<OnboardingScreen> {
  final _pages = PageController();
  int _index = 0;
  bool _busy = false;

  static const _steps = [
    (Icons.edit_outlined, 'onb_write_title', 'onb_write_text'),
    (Icons.touch_app_outlined, 'onb_input_title', 'onb_input_text'),
    (Icons.cloud_sync_outlined, 'onb_sync_title', 'onb_sync_text'),
  ];

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  Future<void> _finish({required bool sample}) async {
    if (_busy) return;
    setState(() => _busy = true);
    final sv = context.services;
    final s = context.s;
    try {
      if (sample) await createSampleNotebook(sv.library, s);
    } catch (_) {
      // The sample is optional; never block the app on it.
    }
    HapticFeedback.lightImpact();
    sv.settings.update((x) => x.onboardingDone = true);
  }

  @override
  Widget build(BuildContext context) {
    final s = context.s;
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final last = _index == _steps.length - 1;
    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            Align(
              alignment: AlignmentDirectional.centerEnd,
              child: Padding(
                padding: const EdgeInsets.all(Space.sm),
                child: TextButton(onPressed: _busy ? null : () => _finish(sample: false), child: Text(s.tr('skip'))),
              ),
            ),
            Expanded(
              child: PageView(
                controller: _pages,
                onPageChanged: (i) => setState(() => _index = i),
                children: [
                  for (final (i, step) in _steps.indexed)
                    LayoutBuilder(
                      builder: (context, box) => SingleChildScrollView(
                        padding: const EdgeInsets.symmetric(horizontal: Space.xl),
                        child: ConstrainedBox(
                          constraints: BoxConstraints(minHeight: box.maxHeight),
                          child: Center(
                            child: ConstrainedBox(
                              constraints: const BoxConstraints(maxWidth: 420),
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  if (i == 0) const BrandLogo(size: 56) else Icon(step.$1, size: 40, color: cs.primary),
                                  const SizedBox(height: Space.xl),
                                  Text(s.tr(step.$2), style: theme.textTheme.headlineMedium),
                                  const SizedBox(height: Space.md),
                                  Text(s.tr(step.$3), style: theme.textTheme.bodyLarge?.copyWith(color: cs.onSurfaceVariant)),
                                  const SizedBox(height: Space.lg),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
            Semantics(
              label: s.tr('step_n', {'n': _index + 1, 'count': _steps.length}),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  for (var i = 0; i < _steps.length; i++)
                    AnimatedContainer(
                      duration: Motion.fast,
                      margin: const EdgeInsets.all(Space.xs),
                      width: 8,
                      height: 8,
                      decoration: BoxDecoration(color: i == _index ? cs.primary : cs.outlineVariant, shape: BoxShape.circle),
                    ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(Space.xl),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 420),
                child: FilledButton(
                  style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(50)),
                  onPressed: _busy ? null : () => last ? _finish(sample: true) : _pages.nextPage(duration: Motion.medium, curve: Motion.curve),
                  child: Text(s.tr(last ? 'get_started' : 'next')),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
