#!/usr/bin/env bash
# macOS-hosted real C++/Swift relay integration. Requires Xcode CLI tools, libcurl, PHP and MariaDB.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
TEMP="$(mktemp -d)"
SERVER_PID=""
CPP_PID=""
cleanup(){
  for pid in "$CPP_PID" "$SERVER_PID"; do if [ -n "$pid" ]; then kill "$pid" 2>/dev/null || true; wait "$pid" 2>/dev/null || true; fi; done
  rm -rf "$TEMP"
}
trap cleanup EXIT
clang++ -std=c++17 -O1 -pthread -I "$ROOT/windows/src/core" "$ROOT/tests/cloud-visits/windows.cpp" -lcurl -o "$TEMP/cpp"
swiftc -swift-version 5 -module-cache-path "$TEMP/cache" \
 "$ROOT/Sources/CatRoam.swift" "$ROOT/Sources/VisitProtocol.swift" "$ROOT/Sources/BattleReport.swift" "$ROOT/Sources/ArenaScript.swift" "$ROOT/Sources/FightBrawlFX.swift" "$ROOT/Sources/CombatPower.swift" "$ROOT/Sources/VisitNetwork.swift" "$ROOT/Sources/CloudVisitClient.swift" \
 "$ROOT/tests/cloud-visits/windows-peer.swift" -o "$TEMP/swift" \
 -framework CoreGraphics -framework Foundation -framework Security -framework Network -framework Combine
"${COOLCAT_TEST_PYTHON:-python3}" "$ROOT/tests/cloud-visits/server.py" "$TEMP/url" > "$TEMP/server.log" 2>&1 &
SERVER_PID=$!
for ((i=0;i<300;i++)); do
 if [ -f "$TEMP/url" ]; then break; fi
 if ! kill -0 "$SERVER_PID" 2>/dev/null; then cat "$TEMP/server.log"; exit 1; fi
 sleep 0.1
done
if [ ! -f "$TEMP/url" ]; then cat "$TEMP/server.log"; exit 1; fi
URL="$(cat "$TEMP/url")"
"$TEMP/cpp" "$URL" accounts
"$TEMP/cpp" "$URL" interop > "$TEMP/cpp.log" 2>&1 &
CPP_PID=$!
if ! "$TEMP/swift" "$URL" > "$TEMP/swift.log"; then cat "$TEMP/swift.log" "$TEMP/cpp.log"; exit 1; fi
if ! wait "$CPP_PID"; then cat "$TEMP/cpp.log"; exit 1; fi
CPP_PID=""
cat "$TEMP/cpp.log"
cat "$TEMP/swift.log"
grep '^official ' "$TEMP/cpp.log" > "$TEMP/cpp.timeline"
grep '^official ' "$TEMP/swift.log" > "$TEMP/swift.timeline"
diff -u "$TEMP/cpp.timeline" "$TEMP/swift.timeline"
echo 'PASS: matching PHP battle id, contact times, HP and playback duration'
