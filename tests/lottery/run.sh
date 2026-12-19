#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/../.."
out="$(mktemp -d /tmp/cc-lottery.XXXXXXXX)"
pid=""
trap 'if [[ -n "$pid" ]]; then kill "$pid" 2>/dev/null || true; wait "$pid" || true; fi; rm -rf "$out"' EXIT
dest="$1"
mkdir -p "$dest"
if [[ ! -x "$dest/check" || "$0" -nt "$dest/check" || -n "$(find Sources tests/lottery -name '*.swift' -newer "$dest/check" -print -quit)" ]]; then
    sources=()
    for f in Sources/*.swift; do
        if [[ "$f" != Sources/main.swift ]]; then sources+=("$f"); fi
    done
    swiftc -I shared/Arcade -swift-version 5 -target "$(uname -m)-apple-macos11.0" -suppress-warnings -j 4 "${sources[@]}" tests/lottery/main.swift -o "$dest/check" \
        -framework AppKit -framework Metal -framework CoreGraphics -framework QuartzCore -framework IOKit \
        -framework CoreAudio -framework CoreMediaIO -framework Accelerate -framework ApplicationServices \
        -framework SwiftUI -framework QuickLookThumbnailing -framework Security
fi
PYTHONDONTWRITEBYTECODE=1 python3 - "$out" <<'PY' >"$dest/server.log" 2>&1 &
import signal, sys
from pathlib import Path
sys.path.insert(0,'tests/cloud-visits')
import server
signal.signal(signal.SIGTERM,server.stop)
server.run(Path(sys.argv[1]),sys.argv[1]+'/url')
PY
pid=$!
for n in {1..200}; do [[ -e "$out/url" ]] && break; sleep .1; done
(
    for n in {1..300}; do [[ -e "$out/sale" ]] && break; sleep .1; done
    day=$(cat "$out/sale")
    mariadb --no-defaults --socket="$out/db.sock" -u root xiaoju_test -e "BEGIN; UPDATE lottery_tickets SET day=day-1; UPDATE lottery_draws SET number='070' WHERE day=$day-1; UPDATE battle_ledger SET ref=$day-1 WHERE kind='lotteryBuy'; UPDATE battle_accounts SET fish_day=fish_day-1; COMMIT;"
    php "$out/xiaoju/lottery-cron.php"
    touch "$out/rollover"
) &
fixture=$!
COOLCAT_DATA_DIR="$out/local" COOLCAT_BUILTIN_PETS_DIR="$PWD/Resources/pets" "$dest/check" "$out" "$(cat "$out/url")"
wait "$fixture"
cp "$out/"*.png "$dest/"
