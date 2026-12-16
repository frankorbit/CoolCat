#!/usr/bin/env bash
# Standalone Swift checks for combat power, stamina, the challenge / duel messages and the octagon arena script;
# never launches the app. Pass --fingerprints to print the arena strike fingerprints the Windows port must match.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
CHECK_DIR="$(mktemp -d)"
trap 'rm -rf "$CHECK_DIR"' EXIT
swiftc -module-cache-path "$CHECK_DIR/cache" \
    "$ROOT/Sources/CatRoam.swift" \
    "$ROOT/Sources/VisitProtocol.swift" "$ROOT/Sources/BattleReport.swift" "$ROOT/Sources/CombatPower.swift" "$ROOT/Sources/FishJar.swift" \
    "$ROOT/Sources/FightBrawlFX.swift" \
    "$ROOT/Sources/ArenaScript.swift" \
    "$ROOT/tests/combat/main.swift" \
    -o "$CHECK_DIR/check" \
    -framework AppKit -framework CoreGraphics -framework Foundation
"$CHECK_DIR/check" "$@"
