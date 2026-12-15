#!/bin/bash
set -euo pipefail
# Official yetone/magpie v0.1.6530. Never build from a floating branch.
ref=42da1e1bf62bb2961d74c04d03065ba0e5f888f8
mkdir -p build
if [[ ! -f build/core.tar.gz ]]; then
    curl -fLsS --retry 3 "https://codeload.github.com/yetone/magpie/tar.gz/$ref" -o build/core.tar.gz
fi
echo '109716235d388b5668335f526b25392e90ee2a694b79b4730c25550e07b1dc47  build/core.tar.gz' | shasum -a 256 -c -
mkdir build/core
tar xzf build/core.tar.gz -C build/core --strip-components=1
# GOOS=ios implies darwin. Prefer upstream's no-AppKit fallbacks; the
# embedded runtime and our small C bridge still need CGO_ENABLED=1.
python3 - <<'PY'
from pathlib import Path
import re
for p in Path('build/core/internal').rglob('*'):
    if p.suffix not in ('.go', '.m') or p.name.endswith('_test.go'): continue
    if p.name=='terminal_apps_darwin.m':
        p.unlink()
        continue
    s=p.read_text()
    line,sep,end=s.partition('\n')
    if line.startswith('//go:build ') and 'darwin' in line and 'cgo' in line:
        # Under ios even !cgo must be selected, so replace the positive atom.
        new=re.sub(r'\bcgo\b','(cgo && !ios)',line)
        p.write_text(new+sep+end)
PY
cp -R Bridge build/core/iosbridge
