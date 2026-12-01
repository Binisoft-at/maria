#!/usr/bin/env bash
# Selects the newest non-beta Xcode 26.x installed on the GitHub macOS runner.
set -euo pipefail
pick=$(python3 - <<'PY'
import glob, re
best = None
for path in glob.glob('/Applications/Xcode_26*.app'):
    name = path.rsplit('/', 1)[-1]
    if re.search(r'beta|Beta', name):
        continue
    m = re.match(r'Xcode_(\d+(?:\.\d+)*)', name)
    if not m:
        continue
    version = tuple(int(x) for x in m.group(1).split('.'))
    rc = 'Release_Candidate' in name or '_RC' in name
    key = (version, not rc)
    if best is None or key > best[0]:
        best = (key, path)
print(best[1] if best else '')
PY
)
if [ -n "$pick" ]; then
  echo "Selecting $pick"
  sudo xcode-select -s "$pick/Contents/Developer"
else
  echo "No Xcode_26*.app found, keeping default"
fi
xcodebuild -version
