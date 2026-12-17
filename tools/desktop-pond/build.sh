#!/bin/bash
set -euo pipefail
d="$(cd "$(dirname "$0")" && pwd)"
cd "$d/../.."
dest="${1:-$PWD/build/desktop-pond}"
mkdir -p "$dest"
out="$dest/DesktopPond.app"
mkdir -p "$out/Contents/MacOS" "$out/Contents/Resources/Home"
cp Resources/Home/Sprites.png "$out/Contents/Resources/Home/"
mkdir -p "$out/Contents/Resources/characters"
cp Resources/characters/xiaohei-studio.png "$out/Contents/Resources/characters/"
cp -R Resources/pets "$out/Contents/Resources/"
cp Resources/AppIcon.icns "$out/Contents/Resources/"
cat > "$out/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleName</key><string>CoolCat 桌面小家</string>
<key>CFBundleExecutable</key><string>DesktopPond</string>
<key>CFBundleIdentifier</key><string>local.coolcat.desktop-pond.tank</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleVersion</key><string>16</string>
<key>LSUIElement</key><true/>
<key>CFBundleIconFile</key><string>AppIcon</string>
<key>NSHighResolutionCapable</key><true/>
</dict></plist>
PLIST
sources=()
while IFS= read -r src; do
    if [[ "$src" != Sources/main.swift ]]; then sources+=("$src"); fi
done < <(sed -n 's|^ *"\$ROOT/\(Sources/[^"]*\.swift\)"$|\1|p' build.sh)
swiftc -swift-version 5 -I shared/Arcade -j 6 -module-cache-path "${TMPDIR:-/tmp}/pond-swift-cache" "${sources[@]}" "$d/"*Tests.swift "$d/main.swift" -o "$out/Contents/MacOS/DesktopPond"
codesign --force -s - "$out"
codesign --verify --strict "$out"
"$out/Contents/MacOS/DesktopPond" --test "$dest"
