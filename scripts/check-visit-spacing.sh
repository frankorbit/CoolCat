#!/usr/bin/env bash
# Standalone Swift scenario tests for visit greeting, co-op slots, and playdate spacing; never launches the app.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
CHECK_DIR="$(mktemp -d)"
trap 'rm -rf "$CHECK_DIR"' EXIT
swiftc -module-cache-path "$CHECK_DIR/cache" \
    "$ROOT/Sources/CatRoam.swift" \
    "$ROOT/Sources/VisitProtocol.swift" "$ROOT/Sources/CombatPower.swift" \
    "$ROOT/tests/visit-spacing/main.swift" \
    -o "$CHECK_DIR/check" \
    -framework CoreGraphics -framework Foundation
"$CHECK_DIR/check"
