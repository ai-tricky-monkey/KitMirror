#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p dist
stage=$(mktemp -d "$PWD/.build-peacerelay.XXXXXXXX")
app="$stage/PeaceRelay.app"
out="$app/Contents"
mkdir -p "$out/MacOS" "$out/Resources/"{kitmirror,script,skill} "$stage/Icon.iconset"
for cpu in arm64 x86_64; do
    triple="$cpu-apple-macosx14.0"
    swift build -j 2 -c release --triple "$triple"
    binary="$(swift build -c release --triple "$triple" --show-bin-path)/PeaceRelay"
    cp "$binary" "$stage/PeaceRelay-$cpu"
done
lipo -create "$stage/PeaceRelay-arm64" "$stage/PeaceRelay-x86_64" -output "$out/MacOS/PeaceRelay"
# Swift release objects can retain absolute source and object paths in Mach-O
# debug entries. Remove them before signing, then check both slices together.
xcrun strip -S "$out/MacOS/PeaceRelay"
python3 - "$out/MacOS/PeaceRelay" <<'PY'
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
cp "$stage/Icon.iconset/icon_128x128.png" "$out/Resources/SidebarIcon.png"
cp kitmirror/*.py "$out/Resources/kitmirror/"
cp script/peacerelay "$out/Resources/script/"
if [[ -f skill/peacerelay/SKILL.md ]]; then cp skill/peacerelay/SKILL.md "$out/Resources/skill/"; fi
cat > "$out/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "https://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>io.kitmirror.desktop</string>
<key>CFBundleDisplayName</key><string>PeaceRelay</string>
<key>CFBundleName</key><string>PeaceRelay</string>
<key>CFBundleExecutable</key><string>PeaceRelay</string>
<key>CFBundleIconFile</key><string>Icon</string>
<key>CFBundleShortVersionString</key><string>0.4.0</string>
<key>CFBundleVersion</key><string>5</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>NSPrincipalClass</key><string>NSApplication</string>
<key>NSHighResolutionCapable</key><true/>
<key>LSMinimumSystemVersion</key><string>14.0</string>
</dict></plist>
PLIST
codesign --force --sign - "$app"
codesign --verify --strict --deep "$app"
if [[ -e dist/PeaceRelay.app ]]; then mv dist/PeaceRelay.app "$stage/previous.app"; fi
mv "$app" dist/
mkdir -p "$stage/PeaceRelay/script"
ditto dist/PeaceRelay.app "$stage/PeaceRelay/PeaceRelay.app"
cp script/install.sh "$stage/PeaceRelay/script/"
cp README.md "$stage/PeaceRelay/"
cp script/Install.command "$stage/PeaceRelay/"
ditto --norsrc --noextattr --noacl -c -k --keepParent "$stage/PeaceRelay" "$stage/PeaceRelay-macOS.zip"
mv "$stage/PeaceRelay-macOS.zip" dist/
lipo -archs dist/PeaceRelay.app/Contents/MacOS/PeaceRelay
dist/PeaceRelay.app/Contents/Resources/script/peacerelay --version
