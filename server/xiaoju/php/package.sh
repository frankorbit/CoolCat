#!/bin/sh
set -eu
cd "$(dirname "$0")"
out=$(mktemp -d)
umask 022
mkdir "$out/xiaoju" "$out/public_html"
cp lottery.php lottery-cron.php breaker.php breaker.mjs common.php cat.php battle.php paw.php BattleRules.php chat.php schema.sql ../templates/index.html "$out/xiaoju/"
mkdir "$out/public_html/static"
cp ../static/app.js ../static/style.css "$out/public_html/static/"
# Optional, versioned static files only. No database changes or upload endpoint.
if [ -n "${COOLCAT_VISIT_PACKS_DIR:-}" ]; then
    dest="$out/public_html/static/pet-packs/v1"
    mkdir -p "$dest"
    cp "$COOLCAT_VISIT_PACKS_DIR/index.json" "$COOLCAT_VISIT_PACKS_DIR/"*.ccpack "$dest/"
    chmod 644 "$dest/"*
fi
if [ -n "${COOLCAT_ARENA_PACKS_DIR:-}" ]; then
    dest="$out/public_html/static/arena-packs/v1"
    mkdir -p "$dest"
    cp "$COOLCAT_ARENA_PACKS_DIR/index.json" "$COOLCAT_ARENA_PACKS_DIR/"*.ccpack "$dest/"
    chmod 644 "$dest/"*
fi
cp public/.htaccess public/index.php "$out/public_html/"
chmod 700 "$out/xiaoju"
chmod 600 "$out/xiaoju/"*
mkdir -p "$out/xiaoju/breaker"
cp -R ../../../prototypes/breaker/simulation ../../../prototypes/breaker/index.html "$out/xiaoju/breaker/"
chmod 755 "$out/public_html" "$out/public_html/static"
chmod 644 "$out/public_html/.htaccess" "$out/public_html/index.php" "$out/public_html/static/"*.css "$out/public_html/static/"*.js
(cd "$out" && zip -q -r xiaoju.zip xiaoju public_html -x '*/.DS_Store')
echo "$out/xiaoju.zip"
