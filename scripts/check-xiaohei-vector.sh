#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
CHECK_DIR="$(mktemp -d)"
trap 'rm -rf "$CHECK_DIR"' EXIT
# Compile the production renderer and all of its dependencies, not a simplified stand-in.
python3 - "$ROOT" "$CHECK_DIR/check" <<'PY'
import platform, re, subprocess, sys
from pathlib import Path
root, out = Path(sys.argv[1]), sys.argv[2]
build = (root/'build.sh').read_text()
sources = [str(root/p) for p in re.findall(r'"\$ROOT/(Sources/[^"\n]+\.swift)"',build) if p != 'Sources/main.swift']
frameworks = re.findall(r'-framework (\w+)',build.split('COMMON_FLAGS=(')[1].split(')')[0])
subprocess.run(['xcrun','swiftc','-sdk',subprocess.check_output(['xcrun','--sdk','macosx','--show-sdk-path'],text=True).strip(),'-target',platform.machine()+'-apple-macos11.0','-swift-version','5','-O','-whole-module-optimization','-num-threads','4','-module-cache-path',str(Path(out).parent/'cache'),*sources,str(root/'tests/xiaohei-vector/main.swift'),*[v for f in frameworks for v in ('-framework',f)],'-o',out],check=True)
PY
ln -s "$ROOT/Resources" "$CHECK_DIR/Resources"
"$CHECK_DIR/check" "${1:-$CHECK_DIR/review}" "$ROOT/Resources/pets/xiaohei-vector.json"
