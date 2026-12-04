#!/usr/bin/env bash
# Generates the Xcode project. INCLUDE_WATCH=false drops the watch app from the iOS
# build (CI only, project.yml in the repo is untouched) – useful while the watch App ID
# isn't fully configured in the developer portal.
set -euo pipefail
if [ "${INCLUDE_WATCH:-true}" = "false" ]; then
  echo "Building the iOS app WITHOUT the embedded watch app."
  python3 - <<'PY'
import re
spec = open("project.yml").read()
pattern = re.compile(r"\n      - target: MariaWatch\n(?:        .*\n)+")
new, count = pattern.subn("\n", spec, count=1)
if count != 1:
    raise SystemExit("could not find the MariaWatch dependency in project.yml")
open("project.yml", "w").write(new)
PY
fi
xcodegen generate
