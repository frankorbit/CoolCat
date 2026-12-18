#!/usr/bin/env bash
# Run with bash tests/home-panel/wallet.sh. Temporary PHP + MariaDB only.
set -euo pipefail
cd "$(dirname "$0")/../.."
temp=$(mktemp -d)
python3 tests/cloud-visits/server.py "$temp/url" > "$temp/server.log" 2>&1 &
pid=$!
cleanup() {
  kill "$pid" 2>/dev/null || true
  wait "$pid" 2>/dev/null || true
  rm -rf "$temp"
}
trap cleanup EXIT
for ((i=0;i<300;i++)); do
  [[ -s "$temp/url" ]] && break
  kill -0 "$pid" 2>/dev/null || break
  sleep 0.1
done
if [[ ! -s "$temp/url" ]]; then tail -20 "$temp/server.log"; exit 1; fi
export PAW_TEST_URL="$(cat "$temp/url")"
bash tests/home-panel/run.sh
