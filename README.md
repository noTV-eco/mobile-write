# noemt Write mobile (`mobile-write`)

Flutter Android and iOS phone/tablet app for handwritten notes that sync with **noemt Write** (`https://write.noemt.dev`). Offline first: everything works without a connection and syncs when one is available.

- **App ID**: Android `dev.noemt.noemt_write` | **Version**: 1.0.0+3
- **Requires**: `sso`, `write`, `design`

## Features

- **Handwriting**: pressure-sensitive pen, pencil, marker, highlighter and brush, stroke or pixel eraser, hold-to-snap shape recognition, freeform or rectangle lasso, text boxes, tape (hide-and-reveal), laser pointer, hand tool, undo/redo, palm and finger rejection (stylus draws, fingers pan and zoom), infinite-feeling pages with paper templates (blank, lined, grid, dot, cornell, music staves, checklist, planner).
- **Notebooks**: library with favorites, trash, search across titles and recognised handwriting, PDF import with page annotation, images, per-notebook page management.
- **Audio synced to ink**: record while writing; tapping a stroke later plays the audio from that moment.
- **Handwriting recognition**: on-device through Google ML Kit digital ink (with a fallback when the model is unavailable); recognised text is searchable.
- **Export**: PDF, PNG and ZIP of pages and whole notebooks.
- **Sync**: notes sync API of `write` (see `ARCHITECTURE.md` and `write/API.md`), authenticated with the `noemt_sso` cookie (stored in secure storage) and an `Origin` header on mutations.
- **German and English** UI following the account language, with key-parity tests.

## Development

```bash
flutter pub get
flutter analyze
flutter test
flutter build apk --release   # debug-signed; picked up automatically by the downloads page
```

`android/gradle.properties` keeps Gradle lean (1.5 GB heap, no daemon, one worker): the shared server cannot afford the 8 GB default. iOS builds need Xcode and are not compiled on the server. Launcher icons come from `design/icons/build.py --mobile-only` (glyph `write`).

## Known limitations

Not verified on a real pen device yet; the iOS Swift code is uncompiled; notebook favorite/trash/sort order/default paper are kept locally only (the notes server does not store them yet).

## CI builds and license

GitHub Actions builds this app on every push to `main` (see `.github/workflows/build.yml`): an Android APK (debug-signed unless the
`ANDROID_KEYSTORE_*` repo secrets are set) and an unsigned iOS `.ipa`, as run artifacts for 30 days and as a GitHub Release for tags `v*`.
The GitHub repository is a read-only mirror of `git.noemt.dev/noemt/mobile-write`.

Released under the [MIT License](LICENSE): free to use, modify and distribute, provided "as is" without warranty; the authors are not liable for any damage arising from its use.
