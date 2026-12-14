#!/bin/sh
set -eu
cd "$(dirname "$0")"
out=$(mktemp -d)
umask 022
mkdir "$out/xiaoju" "$out/public_html"
cp common.php cat.php chat.php schema.sql ../templates/index.html "$out/xiaoju/"
mkdir "$out/public_html/static"
cp ../static/app.js ../static/style.css "$out/public_html/static/"
cp public/.htaccess public/index.php "$out/public_html/"
chmod 700 "$out/xiaoju"
chmod 600 "$out/xiaoju/"*
chmod 755 "$out/public_html" "$out/public_html/static"
chmod 644 "$out/public_html/.htaccess" "$out/public_html/index.php" "$out/public_html/static/"*
(cd "$out" && zip -q -r xiaoju.zip xiaoju public_html -x '*/.DS_Store')
echo "$out/xiaoju.zip"
