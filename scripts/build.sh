#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
swift build -c release
mkdir -p dist
temporary="$(mktemp -d "$(pwd)/dist/.soundz-build.XXXXXX")"
trap 'rm -rf "$temporary"' EXIT
app="$temporary/Soundz.app"
destination="$(pwd)/dist/Soundz.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp .build/release/Soundz "$app/Contents/MacOS/Soundz"
cp Support/Info.plist "$app/Contents/Info.plist"
if [ -f .tools/yt-dlp ]; then
    mkdir -p "$app/Contents/Resources/ThirdParty"
    cp .tools/yt-dlp "$app/Contents/Resources/yt-dlp.zip"
    chmod 644 "$app/Contents/Resources/yt-dlp.zip"
    cp .tools/LICENSE .tools/THIRD_PARTY_LICENSES.txt "$app/Contents/Resources/ThirdParty/"
fi
if [ -d .local-audio ]; then
    mkdir -p "$app/Contents/Resources/Ambience"
    cp .local-audio/*.m4a .local-audio/provenance.json "$app/Contents/Resources/Ambience/"
fi
swift Support/MakeIcon.swift "$temporary/Soundz.iconset"
iconutil -c icns "$temporary/Soundz.iconset" -o "$app/Contents/Resources/AppIcon.icns"
codesign --force --sign - "$app"
codesign --verify --strict "$app"
# Replace the bundle, not a running executable's inode.
if [ -d "$destination" ]; then mv "$destination" "$temporary/Previous.app"; fi
mv "$app" "$destination"
echo "Creada: $destination"
du -sh "$destination"
