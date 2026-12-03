#!/usr/bin/env bash
# Local simulated peers only; no real network connections or preference writes.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
CHECK_DIR="$(mktemp -d)"
trap 'rm -rf "$CHECK_DIR"' EXIT
python3 - "$ROOT" "$CHECK_DIR" <<'PYTEST'
from pathlib import Path
import os, re, shutil, subprocess, sys
root, out = map(Path, sys.argv[1:])
files = re.findall(r'"\$ROOT/(Sources/[^"]+)"', (root / 'build.sh').read_text())
snapshot = out / 'Sources'
snapshot.mkdir()
for source in files:
    shutil.copy2(root / source, snapshot / Path(source).name)
main = snapshot / 'main.swift'
main.write_text((root / 'tests/royal-presence/main.swift').read_text() + '\n' + main.read_text())
env = os.environ.copy()
env.pop('SDKROOT', None)
sdk = subprocess.check_output(['xcrun', '--sdk', 'macosx', '--show-sdk-path'], env=env, text=True).strip()
arch = subprocess.check_output(['uname', '-m'], text=True).strip()
flags = ['-swift-version', '5', '-Onone', '-sdk', sdk, '-target', arch + '-apple-macos11.0',
         '-module-cache-path', str(out / 'cache')]
for framework in ['Security', 'AppKit', 'CoreGraphics', 'QuartzCore', 'IOKit', 'CoreAudio',
                  'CoreMediaIO', 'Accelerate', 'ApplicationServices', 'SwiftUI', 'QuickLookThumbnailing']:
    flags += ['-framework', framework]
subprocess.run(['xcrun', 'swiftc', *flags, *[str(snapshot / Path(p).name) for p in files],
                '-o', str(out / 'check')], env=env, check=True)
subprocess.run([str(out / 'check'), '--royal-presence-tests'], check=True)
PYTEST
