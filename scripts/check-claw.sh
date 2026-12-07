#!/usr/bin/env bash
# Standalone Swift checks for the mechanical claw (rig timing, carried roam, lookbook, grab messages, unlock gesture); never launches the app.
# Pass a directory to also render claw-*.png previews of the claw art there.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
CHECK_DIR="$(mktemp -d)"
trap 'rm -rf "$CHECK_DIR"' EXIT
swiftc -module-cache-path "$CHECK_DIR/cache" \
    "$ROOT/Sources/CatRoam.swift" \
    "$ROOT/Sources/VisitProtocol.swift" "$ROOT/Sources/CombatPower.swift" \
    "$ROOT/Sources/VisitClaw.swift" \
    "$ROOT/Sources/KeyMap.swift" \
    "$ROOT/Sources/KeyHabits.swift" \
    "$ROOT/tests/claw/main.swift" \
    -o "$CHECK_DIR/check" \
    -framework CoreGraphics -framework Foundation -framework ImageIO
"$CHECK_DIR/check" "$@"
