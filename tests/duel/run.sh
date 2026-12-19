#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/../.."
out="${1:-$(mktemp -d)}"
mkdir -p "$out"
php tests/duel/fixtures.php "$out"
sources=()
for f in Sources/*.swift; do
    if [[ "$f" != Sources/main.swift ]]; then sources+=("$f"); fi
done
cp Resources/Rise.ccr "$out/"
cp -R Resources/{Duel,ArenaTitles} "$out/"
python3 - "$out" "${sources[@]}" tests/duel/main.swift <<'PYTHON'
import json,sys,pathlib
d = pathlib.Path(sys.argv[1])/'objects'
d.mkdir(exist_ok=True)
m = {s:{'object':str(d/(pathlib.Path(s).name+'.o')), 'swift-dependencies':str(d/(pathlib.Path(s).name+'.swiftdeps'))} for s in sys.argv[2:]}
m['']={'swift-dependencies':str(d/'master.swiftdeps')}
(d/'map.json').write_text(json.dumps(m))
PYTHON
swiftc -incremental -output-file-map "$out/objects/map.json" -I shared/Arcade -swift-version 5 -suppress-warnings -j 5 "${sources[@]}" tests/duel/main.swift -o "$out/check" \
    -framework AppKit -framework Metal -framework CoreGraphics -framework QuartzCore -framework IOKit \
    -framework CoreAudio -framework CoreMediaIO -framework Accelerate -framework ApplicationServices \
    -framework SwiftUI -framework QuickLookThumbnailing -framework Security
COOLCAT_BUILTIN_PETS_DIR="$PWD/Resources/pets" "$out/check" "$out"
