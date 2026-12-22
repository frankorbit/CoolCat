#!/bin/bash
# One ephemeral PHP instance. Only the private fixture's DB socket is used.
set -euo pipefail
cd "$(dirname "$0")/../.."
out=$(mktemp -d /tmp/cc-lottery-win.XXXXXXXX)
pid=
cleanup() {
    if [[ -n "$pid" ]]; then kill "$pid" 2>/dev/null || true; wait "$pid" || true; fi
    rm -rf "$out"
}
trap cleanup EXIT
clang++ -std=c++17 -O1 -pthread -I windows/src/core tests/cloud-visits/windows.cpp -lcurl -o "$out/check"
PYTHONDONTWRITEBYTECODE=1 python3 - "$out" <<'PY' >"$out/server.log" 2>&1 &
import signal,sys
from pathlib import Path
sys.path.insert(0,'tests/cloud-visits')
import server
signal.signal(signal.SIGTERM,server.stop)
server.run(Path(sys.argv[1]),sys.argv[1]+'/url')
PY
pid=$!
for n in {1..250}; do [[ -e "$out/url" ]] && break; sleep .1; done
"$out/check" "$(cat "$out/url")" lottery | while read -r action data; do
    if [[ "$action" == ROLLOVER && "$data" =~ ^[0-9]+$ ]]; then
        mariadb --no-defaults --socket="$out/db.sock" -u root xiaoju_test -e "
            BEGIN; UPDATE lottery_tickets SET day=day-1;
            UPDATE lottery_draws SET number='070' WHERE day=$data-1;
            UPDATE battle_ledger SET ref=$data-1 WHERE kind='lotteryBuy';
            UPDATE battle_accounts SET fish_day=fish_day-1; COMMIT;"
    else echo "$action $data"; fi
done
