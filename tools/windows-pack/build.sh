#!/bin/bash
# Export the original rig without changing the installed app or personal settings.
set -euo pipefail
cd "$(dirname "$0")/../.."
out="${1:?output directory}"
mkdir -p "$out"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
webp="$(brew --prefix webp)"
cp Sources/*.swift "$work/"
cp tools/windows-pack/main.swift "$work/main.swift"
# Only expose the render passes in this offline build. Refuse silent drift.
python3 - "$work" <<'PY'
from pathlib import Path
import sys
def patch(name,old,new):
    path=Path(sys.argv[1])/(name+'.swift')
    s=path.read_text()
    assert s.count(old)==1,(name,old)
    path.write_text(s.replace(old,new))
patch('SiameseIdle','        pose.drawDesk(keyboard, showLegends: showLegends, keyGlow: keyGlow)\n        pose.drawBackFoot()', '        Capture.split(context)\n        pose.drawBackFoot()')
patch('SiameseIdle','        pose.drawBody()', '        if !Capture.pawOnly { pose.drawBody() }')
patch('SiameseIdle','        let (touched, lip) = pose.drawHead(devicePoint)', '        let (touched, lip): (Bool,CGPoint?) = Capture.pawOnly ? (false,nil) : pose.drawHead(devicePoint)')
patch('SiameseIdle','guard reaction.right <= 0.001 else','guard Capture.typingLeft != true, reaction.right <= 0.001 else')
patch('SiameseIdle','if reaction.left <= 0.001 {','if Capture.typingLeft != false && reaction.left <= 0.001 {')
patch('SiameseDress','        guard !injuries.isEmpty, age > 0', '        let injuries = self.injuries.union(Capture.reflex)\n        guard !injuries.isEmpty, age > 0')
patch('SiameseDress','private struct SiameseGear','struct SiameseGear')
patch('SiameseDress','        accessory != .none || !injuries.isEmpty || cap > 0.02 || crown > 0.02 || headphones > 0.01','        true')
patch('SiameseDress','        if injuries.contains(.bodyWound) || injuries.contains(.limp) {','        do {')
for signature,key in [('let hurt = look.injuries\n        let brow','head'),('func neck(side: Bool) {','neck'),('func wound() {','hip')]:
    new=('Capture.record("head",g)\n        '+signature if key=='head' else signature+'\n        Capture.record("'+key+'",g)')
    patch('SiameseDress',signature,new)
PY
sed -i '' 's/private(set) //g' "$work/CatPhysics.swift"
swiftc -I shared/Arcade -module-cache-path "$work/cache" -j 5 -swift-version 5 -suppress-warnings "$work"/*.swift -o "$work/frames" -L"$webp/lib" -lwebp \
    -framework AppKit -framework CoreGraphics -framework QuartzCore -framework IOKit \
    -framework CoreAudio -framework CoreMediaIO -framework Accelerate -framework ApplicationServices \
    -framework SwiftUI -framework QuickLookThumbnailing -framework Security
COOLCAT_DATA_DIR="$work/data" COOLCAT_BUILTIN_PETS_DIR="$PWD/Resources/pets" "$work/frames" "$out"
