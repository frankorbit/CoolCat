#!/usr/bin/env bash
# Two real Swift transports against a temporary local relay, no production accounts.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
CHECK_DIR="$(mktemp -d)"
TEST_PID=""
cleanup() {
    if [ -n "$TEST_PID" ]; then kill "$TEST_PID" 2>/dev/null || true; wait "$TEST_PID" 2>/dev/null || true; fi
    rm -rf "$CHECK_DIR"
}
trap cleanup EXIT
swiftc -swift-version 5 -module-cache-path "$CHECK_DIR/cache" \
    "$ROOT/Sources/CatRoam.swift" "$ROOT/Sources/VisitProtocol.swift" "$ROOT/Sources/BattleReport.swift" "$ROOT/Sources/CombatPower.swift" \
    "$ROOT/Sources/VisitNetwork.swift" "$ROOT/Sources/CloudVisitClient.swift" \
    "$ROOT/tests/cloud-visits/main.swift" -o "$CHECK_DIR/check" \
    -framework CoreGraphics -framework Foundation -framework Security -framework Network -framework Combine
"${COOLCAT_TEST_PYTHON:-python3}" "$ROOT/tests/cloud-visits/server.py" "$CHECK_DIR/url" > "$CHECK_DIR/server.log" 2>&1 &
TEST_PID=$!
for ((i=0; i<300; i++)); do
    if [ -f "$CHECK_DIR/url" ]; then break; fi
    if ! kill -0 "$TEST_PID" 2>/dev/null; then cat "$CHECK_DIR/server.log"; exit 1; fi
    sleep 0.1
done
if [ ! -f "$CHECK_DIR/url" ]; then cat "$CHECK_DIR/server.log"; echo 'Test server did not start'; exit 1; fi
"$CHECK_DIR/check" "$(cat "$CHECK_DIR/url")" "$CHECK_DIR/url.invite"
