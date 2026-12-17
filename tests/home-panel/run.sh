#!/usr/bin/env bash
# Exercise the real menu panel against a disposable profile without starting AppDelegate.
set -euo pipefail
cd "$(dirname "$0")/../.."
out="$(mktemp -d)"
trap 'rm -rf "$out"' EXIT
sources=()
while IFS= read -r src; do
    if [[ "$src" != Sources/main.swift ]]; then sources+=("$src"); fi
done < <(sed -n 's|^ *"\$ROOT/\(Sources/[^"]*\.swift\)"$|\1|p' build.sh)
swiftc -swift-version 5 -I shared/Arcade -j 6 -module-cache-path "$out/cache" \
    "${sources[@]}" tests/home-panel/main.swift -o "$out/home-panel"
cp -R Resources/Home "$out/Home"
COOLCAT_DATA_DIR="$out/local" "$out/home-panel"
