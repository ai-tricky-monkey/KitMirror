#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p dist
stage=$(mktemp -d "$PWD/.build-kitmirror.XXXXXXXX")
app="$stage/KitMirror.app"
out="$app/Contents"
mkdir -p "$out/MacOS" "$out/Resources/"{kitmirror,script,skill} "$stage/Icon.iconset"
for cpu in arm64 x86_64; do
    triple="$cpu-apple-macosx14.0"
    swift build -j 2 -c release --triple "$triple"
    binary="$(swift build -c release --triple "$triple" --show-bin-path)/KitMirror"
    cp "$binary" "$stage/KitMirror-$cpu"
done
lipo -create "$stage/KitMirror-arm64" "$stage/KitMirror-x86_64" -output "$out/MacOS/KitMirror"
# Swift release objects can retain absolute source and object paths in Mach-O
# debug entries. Remove them before signing, then check both slices together.
xcrun strip -S "$out/MacOS/KitMirror"
python3 - "$out/MacOS/KitMirror" <<'PY'
import os
from pathlib import Path
import sys

binary = Path(sys.argv[1]).read_bytes()
roots = {Path.cwd(), Path.home(), Path.cwd().resolve(), Path.home().resolve()}
if any(p != Path("/") and os.fsencode(str(p) + "/") in binary for p in roots):
    sys.exit("Local build path found in the release executable")
PY
swift script/Icon.swift "$stage/Icon.iconset"
iconutil -c icns -o "$out/Resources/Icon.icns" "$stage/Icon.iconset"
cp kitmirror/*.py "$out/Resources/kitmirror/"
cp script/kitmirror "$out/Resources/script/"
if [[ -f skill/kitmirror/SKILL.md ]]; then cp skill/kitmirror/SKILL.md "$out/Resources/skill/"; fi
cat > "$out/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "https://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>io.kitmirror.desktop</string>
<key>CFBundleName</key><string>KitMirror</string>
<key>CFBundleExecutable</key><string>KitMirror</string>
<key>CFBundleIconFile</key><string>Icon</string>
<key>CFBundleShortVersionString</key><string>0.2.0</string>
<key>CFBundleVersion</key><string>2</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>NSPrincipalClass</key><string>NSApplication</string>
<key>NSHighResolutionCapable</key><true/>
<key>LSMinimumSystemVersion</key><string>14.0</string>
</dict></plist>
PLIST
codesign --force --sign - "$app"
codesign --verify --strict --deep "$app"
if [[ -e dist/KitMirror.app ]]; then mv dist/KitMirror.app "$stage/previous.app"; fi
mv "$app" dist/
mkdir -p "$stage/KitMirror/script"
ditto dist/KitMirror.app "$stage/KitMirror/KitMirror.app"
cp script/install.sh "$stage/KitMirror/script/"
cp README.md "$stage/KitMirror/"
cp script/Install.command "$stage/KitMirror/"
ditto --norsrc --noextattr --noacl -c -k --keepParent "$stage/KitMirror" "$stage/KitMirror-macOS.zip"
mv "$stage/KitMirror-macOS.zip" dist/
lipo -archs dist/KitMirror.app/Contents/MacOS/KitMirror
dist/KitMirror.app/Contents/Resources/script/kitmirror --version
