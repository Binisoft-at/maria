#!/usr/bin/env bash
# Builds Maria for an iPhone simulator, opens every main screen (Debug-only launch arguments,
# see App/Sources/Root/ScreenshotMode.swift) and saves light + dark screenshots to build/screenshots.
set -euo pipefail
out="build/screenshots"
mkdir -p "$out" build/logs

udid=$(xcrun simctl list devices available -j | python3 -c '
import json, re, sys
data = json.load(sys.stdin)["devices"]
best = None
for runtime, devices in data.items():
    if "iOS" not in runtime:
        continue
    for d in devices:
        m = re.match(r"iPhone (\d+) Pro$", d["name"])
        if m:
            key = (int(m.group(1)), runtime)
            if best is None or key > best[0]:
                best = (key, d["udid"], d["name"], runtime)
if best is None:
    for runtime, devices in data.items():
        if "iOS" in runtime:
            for d in devices:
                if d["name"].startswith("iPhone"):
                    best = (None, d["udid"], d["name"], runtime)
print(best[1])
print(best[2] + " · " + best[3], file=sys.stderr)
')
echo "Simulator: $udid"

xcodebuild -project Maria.xcodeproj -scheme Maria-iOS -configuration Debug \
  -destination "id=$udid" -derivedDataPath build/DD \
  CODE_SIGNING_ALLOWED=NO build > build/logs/screenshots-build.log 2>&1 || {
    grep -E "error:" build/logs/screenshots-build.log | sort -u | head -60; exit 1; }
app=$(find build/DD/Build/Products -maxdepth 2 -name "Maria.app" -path "*iphonesimulator*" | head -1)
echo "App: $app"

xcrun simctl boot "$udid" || true
xcrun simctl bootstatus "$udid" -b
xcrun simctl status_bar "$udid" override --time "9:41" --batteryState charged --batteryLevel 100 --cellularMode active --cellularBars 4 --wifiBars 3 || true
xcrun simctl install "$udid" "$app"
bundle=$(/usr/libexec/PlistBuddy -c "Print :CFBundleIdentifier" "$app/Info.plist")

shoot() {   # shoot <name> <wait seconds> <screen> [extra launch args…]
  local name=$1 wait=$2 screen=$3; shift 3
  xcrun simctl terminate "$udid" "$bundle" >/dev/null 2>&1 || true
  xcrun simctl launch "$udid" "$bundle" -MariaScreenshot "$screen" -MariaDemoData \
    -onboarding.done YES -session.countdown 0 -voice.provider apple "$@" >/dev/null
  sleep "$wait"
  xcrun simctl io "$udid" screenshot "$out/$name.png" >/dev/null 2>&1
  echo "  $name"
}

for appearance in light dark; do
  xcrun simctl ui "$udid" appearance "$appearance"
  echo "Appearance: $appearance"
  shoot "01-today-$appearance" 14 today
  shoot "02-library-$appearance" 8 library
  shoot "03-detail-$appearance" 8 detail
  shoot "04-player-ready-$appearance" 8 player-ready
  shoot "05-player-$appearance" 8 player
  shoot "06-player-breath-$appearance" 12 player-breath
  shoot "07-anchors-$appearance" 8 anchors
  shoot "08-journal-$appearance" 8 journal
  shoot "09-import-$appearance" 8 import
  shoot "10-breathe-$appearance" 8 breathe
  shoot "11-onboarding-$appearance" 8 onboarding -onboarding.done NO
  shoot "12-player-completion-$appearance" 10 completion
  shoot "13-search-$appearance" 8 search
  shoot "14-settings-$appearance" 8 settings
done
ls -la "$out"
