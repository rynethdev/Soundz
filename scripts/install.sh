#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
destination="$HOME/Applications/Soundz.app"
mkdir -p "$HOME/Applications"
if [ -d "$destination" ]; then
    identifier="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$destination/Contents/Info.plist")"
    if [ "$identifier" != 'dev.soundz.menubar' ]; then echo 'La app existente tiene otro identificador. Instalación cancelada.' >&2; exit 1; fi
fi
temporary="$(mktemp -d "$HOME/Applications/.soundz-install.XXXXXX")"
trap 'rm -rf "$temporary"' EXIT
ditto dist/Soundz.app "$temporary/Soundz.app"
codesign --verify --strict "$temporary/Soundz.app"
if [ -d "$destination" ]; then mv "$destination" "$temporary/Previous.app"; fi
mv "$temporary/Soundz.app" "$destination"
echo "Instalada: $destination"
