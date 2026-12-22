#!/bin/bash
# Optional arguments: duel.json and ring.json written by tests/arena-pack/run.sh.
set -euo pipefail
cd "$(dirname "$0")/../.."
out=$(mktemp -d)
trap 'rm -rf "$out"' EXIT
webp=$(brew --prefix webp)
# Build a local synthetic skill with 100 ms of silence and a 64px WebP test pattern.
printf 'P6\n64 64\n255\n' >"$out/p.ppm"
dd if=/dev/zero bs=12288 count=1 >>"$out/p.ppm" 2>/dev/null
"$webp/bin/cwebp" -quiet -lossless "$out/p.ppm" -o "$out/i.webp"
python3 - "$out" <<'PY'
from pathlib import Path
import base64,json,sys
folder=Path(sys.argv[1])
source=Path('Resources/ArenaPacks')
blob=(source/(json.loads((source/'index.json').read_text())['siamese-v2']['sha256']+'.ccpack')).read_bytes()
n=int.from_bytes(blob[:4],'big')
meta=json.loads(blob[4:4+n])
meta['skills'].insert(1,dict(meta['skills'][2],id='meteor',title='流星试招',damageWeight=170,
    pcm=base64.b64encode(bytes(3200)).decode(),icon=base64.b64encode((folder/'i.webp').read_bytes()).decode()))
data=json.dumps(meta,separators=(',',':')).encode()
(folder/'skill.ccpack').write_bytes(len(data).to_bytes(4,'big')+data+blob[4+n:])
PY
clang++ -std=c++17 -O1 -Wall -Wextra -Werror -Iwindows/src/core -I"$webp/include" -L"$webp/lib" -lwebp tests/desktop-parity/main.cpp -o "$out/check"
"$out/check" "$out/skill.ccpack" "$@"
