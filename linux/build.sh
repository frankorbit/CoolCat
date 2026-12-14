#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")" && pwd)"
OUT="$ROOT/coolcat"

echo "==> Building CoolCat for Linux (C++17 / GTK3 + Cairo + XInput2 + evdev)..."
# Release builds run inside Debian 10 (glibc 2.28 / GCC 8, see .github/workflows/build.yml) so the
# binary also starts on 统信 UOS 20 and 银河麒麟 V10, whose glibc is older than Ubuntu 22.04's.
PAPER_DIR="$(mktemp -d)"
trap 'rm -f "$PAPER_DIR/paper.c" "$PAPER_DIR/paper.o"; rmdir "$PAPER_DIR"' EXIT
glib-compile-resources "$ROOT/paper.gresource.xml" --sourcedir="$ROOT/../Resources/PaperKit" --generate-source --target="$PAPER_DIR/paper.c"
cc -c "$PAPER_DIR/paper.c" -o "$PAPER_DIR/paper.o" $(pkg-config --cflags gio-2.0)
g++ -std=c++17 -O2 -Wall -Wextra \
    "$ROOT/src/main.cpp" "$PAPER_DIR/paper.o" \
    -o "$OUT" \
    $(pkg-config --cflags --libs gtk+-3.0 cairo x11 xi) \
    -lpthread

strip "$OUT" || true

# Report the newest glibc symbol the binary needs (must stay <= 2.28 for 统信 UOS 20 / 麒麟 V10).
if command -v objdump >/dev/null 2>&1; then
    NEED="$(objdump -T "$OUT" | grep -o 'GLIBC_[0-9][0-9.]*' | sort -uV | tail -1)"
    echo "==> Requires ${NEED:-unknown}"
    if [ -n "${COOLCAT_MAX_GLIBC:-}" ] && [ -n "$NEED" ] && \
       [ "$(printf '%s\n%s\n' "GLIBC_${COOLCAT_MAX_GLIBC}" "$NEED" | sort -V | tail -1)" != "GLIBC_${COOLCAT_MAX_GLIBC}" ]; then
        echo "[ERROR] $NEED is newer than GLIBC_${COOLCAT_MAX_GLIBC}: old 统信/麒麟 systems could not run it." >&2
        exit 1
    fi
fi
echo "==> Built successfully: $OUT ($(du -h "$OUT" | cut -f1))"
