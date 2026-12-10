#!/usr/bin/env bash
# Copy this package into Flutter app repos as packages/noemt_m3e (vendored, so every app repo builds alone,
# also on CI machines that only check out that one repo). Apps depend on it with `path: packages/noemt_m3e`.
#
#   tool/sync.sh /path/to/mobile-music [/path/to/mobile-chat ...]
#   tool/sync.sh --check /path/to/mobile-music ...   # exit 1 when a vendored copy differs from this source
set -euo pipefail
SRC="$(cd "$(dirname "$0")/.." && pwd)"
CHECK=0
if [ "${1:-}" = "--check" ]; then CHECK=1; shift; fi
[ $# -gt 0 ] || { echo "usage: $0 [--check] <app-dir>..." >&2; exit 2; }
FILES=(pubspec.yaml .gitignore lib fonts test tool README.md)
status=0
for app in "$@"; do
  dest="$app/packages/noemt_m3e"
  if [ $CHECK = 1 ]; then
    for f in "${FILES[@]}"; do
      [ -e "$SRC/$f" ] || continue
      if ! diff -rq --exclude=.dart_tool --exclude=build --exclude=pubspec.lock --exclude=VENDORED "$SRC/$f" "$dest/$f" >/dev/null 2>&1; then
        echo "out of date: $dest ($f)"; status=1
      fi
    done
    continue
  fi
  mkdir -p "$dest"
  for f in "${FILES[@]}"; do
    [ -e "$SRC/$f" ] || continue
    rm -rf "${dest:?}/$f"
    cp -R "$SRC/$f" "$dest/$f"
  done
  rm -rf "$dest/.dart_tool" "$dest/build" "$dest/pubspec.lock"
  rev="$(git -C "$SRC" rev-parse --short HEAD 2>/dev/null || echo unknown)"
  printf 'Vendored from plugins/design/flutter/m3e (design repo %s). Do not edit here: change the source and run tool/sync.sh.\n' "$rev" > "$dest/VENDORED"
  echo "synced $dest"
done
exit $status
