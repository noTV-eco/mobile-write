# noemt_m3e

Material 3 Expressive for the noTV Flutter apps (`mobile-chat`, `mobile-mail`, `mobile-music`, `mobile-remote`,
`mobile-video`, `mobile-write`). Implemented once here, vendored into each app as `packages/noemt_m3e`.

- **Account theme** (`AccountTheme`, `AccountThemeController`): the same `{scheme, seed, mode, contrast, scale}` the web
  apps use, read from `GET https://account.noemt.dev/sso/theme`, kept live via the account events socket
  (`wss://account.noemt.dev/sso/events`, `theme` / `language` / `session` events), cached for an instant first frame,
  written with `PUT /sso/theme` (last writer wins by `updatedAt`). No account theme: Android dynamic colour, then the
  app accent.
- **ThemeData** (`NoemtM3e.theme`): `ColorScheme.fromSeed` with the account's scheme variant and contrast, Roboto Flex
  (bundled static 400–800, Latin subset, OFL), M3E shape scale on every component, press shape-morph on buttons, tonal
  navigation bar/rail, 2024 progress and slider styles, FadeForwards / Cupertino page transitions.
- **Size**: the account UI size becomes a text-scale multiplier (`M3eScale.wrap` in `MaterialApp.builder`) and density.
- **Widgets**: `M3eShapeAvatar` / `M3eShapeBorder` (cookie, scallop, flower, sunny, clover …), `M3eLoadingIndicator`
  (morphing), `M3eStateView` (loading / empty / error / offline), `M3eListGroup` (segmented list), `M3eSectionHeader`,
  `M3eNavigationScaffold` (bar → rail → extended rail), `AppearanceTile` / `showAppearanceSheet`, `M3eHaptics`.
- **Tokens**: `M3eShape`, `M3eSpace` (16 dp page margin), `M3eMotion` (spring tokens, `SpringCurve`), `WindowSize`.
- **Text**: German and English (`M3eStrings`, follows the app locale).

Note: Flutter's colour utilities implement the 2021 dynamic-colour spec; the web uses the 2025 spec, so tones can differ slightly.

## Using it in an app

```yaml
dependencies:
  noemt_m3e:
    path: packages/noemt_m3e
```

```dart
final theme = AccountThemeController(headers: () => sso.themeHeaders(), fallbackSeed: appAccent);
await theme.start();           // cached theme, before the first frame
theme.connect();               // after sign-in; disconnect() on sign-out
AccountThemeBuilder(controller: theme, builder: (context, light, dark, mode) => MaterialApp(
  theme: light, darkTheme: dark, themeMode: mode, builder: M3eScale.wrap, ...));
```

## Updating the vendored copies

Change files here, run `flutter test` in this folder, then `tool/sync.sh ../../../mobile-*` (or the worktree paths) and
commit each app. `tool/sync.sh --check <app>` fails when a copy is out of date.
