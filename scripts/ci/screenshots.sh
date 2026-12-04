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

# Unsigned simulator build (the simulator refuses ad-hoc builds that carry iCloud/HealthKit entitlements).
xcodebuild -project Maria.xcodeproj -scheme Maria-iOS -configuration Debug \
  -destination "id=$udid" -derivedDataPath build/DD \
  CODE_SIGNING_ALLOWED=NO build > build/logs/screenshots-build.log 2>&1 || {
    grep -E "error:" build/logs/screenshots-build.log | sort -u | head -60; exit 1; }
app=$(find build/DD/Build/Products -maxdepth 2 -name "Maria.app" -path "*iphonesimulator*" | head -1)
echo "App: $app"
# The simulator only launches signed apps, but refuses ad-hoc signatures with iCloud/HealthKit
# entitlements – so sign ad hoc without entitlements (the app falls back to a local store).
codesign --force --deep --sign - --timestamp=none "$app"
codesign --verify --deep "$app" && echo "Ad-hoc signed without entitlements"

xcrun simctl boot "$udid" || true
xcrun simctl bootstatus "$udid" -b
xcrun simctl status_bar "$udid" override --time "9:41" --batteryState charged --batteryLevel 100 --cellularMode active --cellularBars 4 --wifiBars 3 || true
xcrun simctl install "$udid" "$app"
bundle=$(/usr/libexec/PlistBuddy -c "Print :CFBundleIdentifier" "$app/Info.plist")

echo "===== Diagnostics ====="
plutil -p "$app/Info.plist" | grep -E "MinimumOSVersion|DTPlatformName|DTSDKName|UIDeviceFamily|CFBundleSupportedPlatforms|CFBundleExecutable|UIRequiredDeviceCapabilities" || true
lipo -info "$app/$(/usr/libexec/PlistBuddy -c 'Print :CFBundleExecutable' "$app/Info.plist")" || true
codesign -dv "$app" 2>&1 | grep -E "Identifier|Format|Signature|TeamIdentifier" || true
ls "$app" | head -40
xcrun simctl listapps "$udid" 2>/dev/null | grep -A12 "\"$bundle\"" | head -16 || true
if xcrun simctl launch "$udid" com.apple.Preferences >/dev/null 2>&1; then echo "Settings app launches: yes"; else echo "Settings app launches: NO"; fi
sleep 3; xcrun simctl terminate "$udid" com.apple.Preferences >/dev/null 2>&1 || true
if xcrun simctl launch "$udid" "$bundle" > build/logs/plain-launch.txt 2>&1; then echo "Plain launch: yes"; else echo "Plain launch: NO"; cat build/logs/plain-launch.txt; fi
sleep 4
xcrun simctl spawn "$udid" log show --last 2m --style compact \
  --predicate 'process == "SpringBoard" OR process == "runningboardd" OR process == "launchd_sim" OR process == "installcoordinationd" OR subsystem == "com.apple.FrontBoard"' 2>/dev/null \
  | grep -iE "maria|denied|deny|refus|not allowed|policy|signature|placeholder" | tail -40 || true
echo "===== End diagnostics ====="

mkdir -p "$out/logs"
crash_dir="$HOME/Library/Logs/DiagnosticReports"
shoot() {   # shoot <name> <wait seconds> <screen> [extra launch args…]
  local name=$1 wait=$2 screen=$3; shift 3
  xcrun simctl terminate "$udid" "$bundle" >/dev/null 2>&1 || true
  local before
  before=$(ls "$crash_dir" 2>/dev/null | wc -l | tr -d ' ')
  xcrun simctl launch --stdout="$out/logs/$name.out.txt" --stderr="$out/logs/$name.err.txt" "$udid" "$bundle" \
    -MariaScreenshot "$screen" -MariaDemoData \
    -onboarding.done YES -session.countdown 0 -voice.provider apple "$@" > "$out/logs/$name.launch.txt" 2>&1 \
    || echo "    launch failed: $(tail -2 "$out/logs/$name.launch.txt" | tr '\n' ' ')"
  sleep "$wait"
  xcrun simctl io "$udid" screenshot "$out/$name.png" >/dev/null 2>&1
  local running="running"
  xcrun simctl spawn "$udid" launchctl list 2>/dev/null | grep -q "$bundle" || running="NOT RUNNING"
  echo "  $name ($running)"
  local after
  after=$(ls "$crash_dir" 2>/dev/null | wc -l | tr -d ' ')
  if [ "$after" != "$before" ]; then
    latest=$(ls -t "$crash_dir" | head -1)
    cp "$crash_dir/$latest" "$out/logs/$name.crash.txt" 2>/dev/null || true
    echo "    crash report: $latest"
  fi
}

for appearance in light dark; do
  xcrun simctl ui "$udid" appearance "$appearance"
  echo "Appearance: $appearance"
  shoot "01-today-$appearance" 25 today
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
echo "===== Maria log (last 3 min, errors and faults) ====="
xcrun simctl spawn "$udid" log show --last 3m --style compact --predicate 'process == "Maria" AND (messageType == error OR messageType == fault)' 2>/dev/null | tail -60 || true
echo "===== First launch stderr (light/today) ====="
head -c 6000 "$out/logs/01-today-light.err.txt" 2>/dev/null || true
for c in "$out"/logs/*.crash.txt; do
  [ -f "$c" ] || continue
  echo "===== $(basename "$c") ====="
  grep -E "Exception Type|Termination Reason|Crashed Thread|Application Specific|^\"exception\"|\"type\"|asi|Thread [0-9]+ Crashed" "$c" | head -20
  sed -n '1,120p' "$c" | grep -E "Maria|SwiftData|libswift|fatal|Fatal" | head -30
  break
done
