#!/usr/bin/env bash
# Generates the Xcode project. INCLUDE_WATCH=false drops the watch app from the iOS
# build (CI only, project.yml in the repo is untouched) – useful while the watch App ID
# isn't fully configured in the developer portal. INCLUDE_WIDGETS=false likewise drops the
# widget extensions (iPhone widgets/Live Activity/Controls and the watch complications) from
# both apps – the escape hatch if their App IDs ever break signing.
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
if [ "${INCLUDE_WIDGETS:-true}" = "false" ]; then
  echo "Building the apps WITHOUT the widget extensions."
  python3 - <<'PY'
import re
spec = open("project.yml").read()
for target in ("MariaWidgets", "MariaWatchWidgets"):
    pattern = re.compile(r"\n      - target: " + target + r"\n(?:        .*\n)*")
    spec, count = pattern.subn("\n", spec, count=1)
    if count != 1:
        raise SystemExit(f"could not find the {target} dependency in project.yml")
open("project.yml", "w").write(spec)
PY
fi
xcodegen generate
