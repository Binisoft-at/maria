#!/usr/bin/env bash
# Builds Maria for an iPhone simulator, opens every main screen (Debug-only launch arguments,
# see App/Sources/Root/ScreenshotMode.swift) and saves light + dark screenshots to build/screenshots.
set -euo pipefail

# A hung simctl call (a sluggish simulator) must cost one shot, not the whole job: SIGALRM ends it.
limit() { local seconds=$1; shift; perl -e 'alarm shift; exec { $ARGV[0] } @ARGV or die "exec $ARGV[0]: $!\n"' "$seconds" "$@"; }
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

mkdir -p "$out/logs"
crash_dir="$HOME/Library/Logs/DiagnosticReports"
data_dir=$(xcrun simctl get_app_container "$udid" "$bundle" data)
ready="$data_dir/Documents/screenshot-ready.txt"
# Warm-up launch: seeds the local store, inserts the demo data and compiles shaders,
# so the first real screenshots don't race a cold start.
rm -f "$ready"
if xcrun simctl launch "$udid" "$bundle" -MariaScreenshot today -MariaDemoData -onboarding.done YES > build/logs/warmup-launch.txt 2>&1; then
  waited=0
  while [ ! -f "$ready" ] && [ "$waited" -lt 150 ]; do sleep 1; waited=$((waited + 1)); done
  echo "Warm-up launch ready after ${waited}s"
else
  echo "Warm-up launch FAILED"; cat build/logs/warmup-launch.txt
fi
sleep 5
xcrun simctl terminate "$udid" "$bundle" >/dev/null 2>&1 || true

shoot() {   # shoot <name> <settle seconds> <screen> [extra launch args…]
  local name=$1 settle=$2 screen=$3; shift 3
  limit 30 xcrun simctl terminate "$udid" "$bundle" >/dev/null 2>&1 || true
  rm -f "$ready"
  local before
  before=$(ls "$crash_dir" 2>/dev/null | wc -l | tr -d ' ')
  limit 90 xcrun simctl launch --stdout="$PWD/$out/logs/$name.out.txt" --stderr="$PWD/$out/logs/$name.err.txt" "$udid" "$bundle" \
    -MariaScreenshot "$screen" -MariaDemoData \
    -onboarding.done YES -session.countdown 0 -session.autoDim NO -voice.provider apple "$@" > "$out/logs/$name.launch.txt" 2>&1 \
    || echo "    launch failed: $(tail -2 "$out/logs/$name.launch.txt" | tr '\n' ' ')"
  # The app writes the ready file once the screen is open (ScreenshotMode.signalReady).
  local waited=0
  while [ ! -f "$ready" ] && [ "$waited" -lt 90 ]; do sleep 1; waited=$((waited + 1)); done
  sleep "$settle"
  limit 60 xcrun simctl io "$udid" screenshot "$out/$name.png" >/dev/null 2>&1 || echo "    screenshot failed"
  if [ -f "$ready" ]; then echo "  $name (ready after ${waited}s)"; else echo "  $name (NOT READY after ${waited}s)"; fi
  local after
  after=$(ls "$crash_dir" 2>/dev/null | wc -l | tr -d ' ')
  if [ "$after" != "$before" ]; then
    latest=$(ls -t "$crash_dir" | grep "^Maria" | head -1 || true)
    if [ -n "$latest" ]; then
      cp "$crash_dir/$latest" "$out/logs/$name.crash.txt" 2>/dev/null || true
      echo "    crash report: $latest"
    fi
  fi
}

for appearance in light dark; do
  xcrun simctl ui "$udid" appearance "$appearance"
  echo "Appearance: $appearance"
  shoot "01-today-$appearance" 4 today
  shoot "02-library-$appearance" 3 library
  shoot "03-detail-$appearance" 4 detail
  shoot "04-player-ready-$appearance" 4 player-ready
  shoot "05-player-$appearance" 7 player
  shoot "06-player-breath-$appearance" 6 player-breath
  shoot "07-anchors-$appearance" 3 anchors
  shoot "08-journal-$appearance" 8 journal
  shoot "09-import-$appearance" 3 import
  shoot "10-breathe-$appearance" 4 breathe
  shoot "11-onboarding-$appearance" 3 onboarding -onboarding.done NO
  shoot "12-player-completion-$appearance" 5 completion
  shoot "13-search-$appearance" 3 search
  shoot "14-settings-$appearance" 3 settings
  shoot "15-checkin-$appearance" 3 checkin
  shoot "16-checkin-result-$appearance" 4 checkin-result
  shoot "17-detail-breathing-$appearance" 5 detail-breathing
  shoot "18-routine-plank-$appearance" 5 routine-plank
  shoot "19-routine-breathing-$appearance" 5 routine-breathing
  shoot "20-routine-summary-$appearance" 5 routine-summary
  shoot "21-routine-editor-$appearance" 4 routine-editor
  shoot "22-routine-shower-$appearance" 5 routine-shower
  shoot "23-routine-prayer-$appearance" 5 routine-prayer
  shoot "24-prayers-$appearance" 4 prayers
  shoot "25-prayer-run-$appearance" 5 prayer-run
  shoot "26-incantations-$appearance" 4 incantations
  shoot "27-rituals-$appearance" 4 rituals
  shoot "28-settings-voice-$appearance" 4 settings-voice
  shoot "29-today-morning-$appearance" 4 today -MariaNow 07:30
  shoot "30-today-evening-$appearance" 4 today -MariaNow 20:15
  shoot "31-routine-leftout-$appearance" 5 routine-leftout
  shoot "32-widgets-$appearance" 4 widgets
  shoot "33-widgets-live-$appearance" 4 widgets-live
  shoot "34-routine-shower-final-$appearance" 5 routine-shower-final
  shoot "35-routine-done-$appearance" 5 routine-done
  shoot "36-routine-undo-$appearance" 5 routine-undo
  shoot "37-routine-overview-$appearance" 5 routine-overview
  shoot "38-routine-editor-reorder-$appearance" 4 routine-editor-reorder
  shoot "39-buddy-gallery-$appearance" 4 buddy-gallery
  shoot "39b-buddy-components-$appearance" 4 buddy-components
  shoot "39c-buddy-tokens-$appearance" 4 buddy-tokens
  # Buddy states and empty states (the app takes the demo journal or prayers out of its local store for these;
  # the next shot with demo data puts them back).
  shoot "40-today-first-use-$appearance" 4 today-first-use -MariaNow 12:30
  shoot "41-today-reentry-$appearance" 4 today-reentry -MariaNow 12:30
  shoot "42-journal-empty-$appearance" 5 journal-empty
  shoot "43-prayers-empty-$appearance" 4 prayers-empty
  shoot "44-search-empty-$appearance" 4 search-empty -MariaSearchQuery "Trampolin"
  # Mind & Soul, journal, weekly check, base and coach (MindDemo fills the demo journal, checks and check-ins;
  # mind-empty takes them out again).
  shoot "45-mind-$appearance" 4 mind
  shoot "46-mind-score-$appearance" 4 mind-score
  shoot "47-mind-soul-$appearance" 4 mind-soul
  shoot "48-mind-journal-$appearance" 4 mind-journal
  shoot "49-mind-write-$appearance" 4 mind-write
  shoot "50-mind-privacy-$appearance" 5 mind-privacy
  shoot "51-mind-weekly-$appearance" 4 mind-weekly
  shoot "52-mind-profile-$appearance" 4 mind-profile
  shoot "53-coach-$appearance" 5 coach
  shoot "54-coach-setup-$appearance" 4 coach-setup
  shoot "55-mind-empty-$appearance" 4 mind-empty
  # The test notes the floating feedback button opens (made-up entries).
  shoot "56-test-feedback-$appearance" 4 test-feedback
  shoot "57-feedback-button-$appearance" 4 today-feedback-button
done
ls -la "$out"
echo "===== Maria log (last 3 min, errors and faults) ====="
xcrun simctl spawn "$udid" log show --last 3m --style compact --predicate 'process == "Maria" AND (messageType == error OR messageType == fault)' 2>/dev/null | tail -60 || true
echo "===== First launch stderr (light/today) ====="
head -c 6000 "$out/logs/01-today-light.err.txt" 2>/dev/null || true
for c in "$out"/logs/*.crash.txt; do
  [ -f "$c" ] || continue
  echo "===== $(basename "$c") ====="
  python3 - "$c" <<'PY2' || true
import json, sys
raw = open(sys.argv[1]).read()
report = json.loads(raw.split("\n", 1)[1])
print(report.get("exception"), report.get("termination", {}).get("indicator"))
images = report.get("usedImages", [])
thread = report["threads"][report.get("faultingThread", 0)]
print("queue:", thread.get("queue"))
for frame in thread.get("frames", [])[:25]:
    image = images[frame["imageIndex"]].get("name", "?") if frame.get("imageIndex", -1) < len(images) else "?"
    print(" ", image, frame.get("symbol", "?")[:160])
PY2
  break
done
