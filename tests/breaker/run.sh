#!/bin/bash
set -eu
cd "$(dirname "$0")/../.."
out=$(mktemp -d /private/tmp/coolcat-breaker.XXXXXXXX)
trap 'rm -rf "$out"' EXIT
# A loose executable misses Bundle.resourceURL's relative base in a real .app.
app="$out/车库 Smoke.app/Contents"
mkdir -p "$app/MacOS"
cp Resources/Info.plist "$app/Info.plist"
/usr/libexec/PlistBuddy -c "Set :CFBundleIdentifier local.coolcat.breakersmoke" "$app/Info.plist"
swiftc -swift-version 5 Sources/BreakerWindow.swift tests/breaker/main.swift -o "$app/MacOS/CoolCat"
codesign --force --sign - "$out/车库 Smoke.app"
BREAKER_EXPECT_MISSING=1 "$app/MacOS/CoolCat"
python3 tools/bundle-breaker.py "$app/Resources/Breaker/index.html"
codesign --force --sign - "$out/车库 Smoke.app"
"$app/MacOS/CoolCat"
