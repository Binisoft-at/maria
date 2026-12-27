#!/usr/bin/env bash
# Builds the watch app for watch simulators (a large and the smallest available case), opens
# every main watch screen (Debug-only launch arguments, see Watch/Sources/WatchScreenshotMode.swift)
# and saves screenshots to build/screenshots/watch.
set -euo pipefail

# A hung simctl call (a sluggish simulator) must cost one shot, not the whole job: SIGALRM ends it.
limit() { local seconds=$1; shift; perl -e 'alarm shift; exec { $ARGV[0] } @ARGV or die "exec $ARGV[0]: $!\n"' "$seconds" "$@"; }
out="build/screenshots/watch"
mkdir -p "$out/logs" build/logs

# "<udid> <label>" per line: the newest large watch and the smallest case available.
devices=$(xcrun simctl list devices available -j | python3 -c '
import json, re, sys
data = json.load(sys.stdin)["devices"]
watches = []
for runtime, devices in data.items():
    if "watchOS" not in runtime:
        continue
    version = tuple(int(x) for x in re.findall(r"\d+", runtime.split("watchOS")[-1])[:2])
    for d in devices:
        m = re.search(r"\((\d+)mm\)", d["name"])
        if d["name"].startswith("Apple Watch") and m:
            watches.append((version, int(m.group(1)), d["name"], d["udid"]))
if not watches:
    sys.exit("no watch simulator available")
newest = max(w[0] for w in watches)
current = [w for w in watches if w[0] == newest]
large = max(current, key=lambda w: (w[1], "Ultra" not in w[2], w[2]))
small = min(current, key=lambda w: (w[1], w[2]))
picked = [large] if large == small else [large, small]
for w in picked:
    print(w[3], str(w[1]) + "mm")
    print(w[2], "· watchOS", ".".join(map(str, w[0])), file=sys.stderr)
')
first_udid=$(echo "$devices" | head -1 | cut -d" " -f1)

xcodebuild -project Maria.xcodeproj -scheme MariaWatch -configuration Debug \
  -destination "id=$first_udid" -derivedDataPath build/DDWatch \
  CODE_SIGNING_ALLOWED=NO build > build/logs/watch-screenshots-build.log 2>&1 || {
    grep -E "error:" build/logs/watch-screenshots-build.log | sort -u | head -60; exit 1; }
app=$(find build/DDWatch/Build/Products -maxdepth 2 -name "MariaWatch.app" -path "*watchsimulator*" | head -1)
echo "App: $app"
# Screenshot runs have no paired iPhone: let the app launch on its own. The pulse stays off (-watch.heartRate NO):
# terminating the app during a workout session makes watchOS relaunch it for recovery without the screenshot
# arguments, and that launch touches CloudKit, which traps in an unsigned build.
/usr/libexec/PlistBuddy -c "Set :WKRunsIndependentlyOfCompanionApp true" "$app/Info.plist" || true
codesign --force --deep --sign - --timestamp=none "$app"
bundle=$(/usr/libexec/PlistBuddy -c "Print :CFBundleIdentifier" "$app/Info.plist")
crash_dir="$HOME/Library/Logs/DiagnosticReports"

echo "$devices" | while read -r udid size; do
  [ -n "$udid" ] || continue
  echo "Watch $size: $udid"
  xcrun simctl boot "$udid" || true
  xcrun simctl bootstatus "$udid" -b
  xcrun simctl status_bar "$udid" override --time "9:41" >/dev/null 2>&1 || true
  xcrun simctl install "$udid" "$app"
  data_dir=$(xcrun simctl get_app_container "$udid" "$bundle" data)
  ready="$data_dir/Documents/screenshot-ready.txt"

  shoot() {   # shoot <name> <settle seconds> <screen> [extra launch arguments, e.g. -MariaHour 7.5 -MariaDimmed YES]
    local name="$size-$1" settle=$2 screen=$3
    shift 3
    limit 30 xcrun simctl terminate "$udid" "$bundle" >/dev/null 2>&1 || true
    rm -f "$ready"
    local before
    before=$(ls "$crash_dir" 2>/dev/null | wc -l | tr -d ' ')
    limit 90 xcrun simctl launch --stdout="$PWD/$out/logs/$name.out.txt" --stderr="$PWD/$out/logs/$name.err.txt" "$udid" "$bundle" \
      -MariaScreenshot "$screen" -MariaDemoData -watch.heartRate NO "$@" > "$out/logs/$name.launch.txt" 2>&1 \
      || echo "    launch failed: $(tail -2 "$out/logs/$name.launch.txt" | tr '\n' ' ')"
    local waited=0
    while [ ! -f "$ready" ] && [ "$waited" -lt 90 ]; do sleep 1; waited=$((waited + 1)); done
    sleep "$settle"
    limit 60 xcrun simctl io "$udid" screenshot "$out/$name.png" >/dev/null 2>&1 || echo "    screenshot failed"
    if [ -f "$ready" ]; then echo "  $name (ready after ${waited}s)"; else echo "  $name (NOT READY after ${waited}s)"; fi
    local after
    after=$(ls "$crash_dir" 2>/dev/null | wc -l | tr -d ' ')
    if [ "$after" != "$before" ]; then
      latest=$(ls -t "$crash_dir" | grep "^MariaWatch" | head -1 || true)
      if [ -n "$latest" ]; then cp "$crash_dir/$latest" "$out/logs/$name.crash.txt" 2>/dev/null || true; echo "    crash report: $latest"; fi
    fi
  }

  # Warm-up: seeds the local store and compiles shaders.
  shoot "00-warmup" 3 home
  rm -f "$out/$size-00-warmup.png"
  # The home screen picks for the hour: the routine in the morning, the made-up evening prayer at its usual time.
  shoot "01-home" 3 home -MariaHour 7.5
  shoot "02-home-evening" 3 home -MariaHour 19.5
  shoot "03-breathe-setup" 3 breathe-setup
  shoot "04-session" 5 session
  shoot "05-session-breath" 5 session-breath
  shoot "06-session-summary" 4 session-summary
  shoot "07-routine-start" 4 routine-start
  shoot "08-routine-plank" 4 routine-plank
  shoot "09-routine-wimhof" 4 routine-wimhof
  shoot "10-routine-prayer" 4 routine-prayer
  shoot "11-routine-summary" 4 routine-summary
  shoot "12-prayer-run" 4 prayer-run
  shoot "13-routine-end-confirm" 5 routine-end-confirm
  shoot "14-incantation-run" 4 incantation-run
  shoot "15-routine-controls" 5 routine-controls
  shoot "16-routine-sequence" 5 routine-sequence
  shoot "17-session-controls" 5 session-controls
  shoot "18-home-breathe" 3 home-breathe -MariaHour 7.5
  shoot "19-home-prayers" 3 home-prayers -MariaHour 19.5
  shoot "20-home-practices" 3 home-practices
  shoot "21-home-today" 3 home-today
  shoot "22-settings" 3 settings
  shoot "23-incantation-help" 3 incantation-help
  shoot "24-routine-check" 4 routine-check
  # Always-On (wrist down): dimmed backdrop, minutes instead of seconds, a still orb.
  shoot "25-session-dimmed" 5 session-breath -MariaDimmed YES
  shoot "26-routine-plank-dimmed" 4 routine-plank -MariaDimmed YES
  # The routine run: the cold shower (and its last seconds), a step's clear end, Undo, going back, the breathing,
  # the volume while the crown turns (Maria's volume at 70 %), the wrap-up after the last step, Theater Mode help.
  shoot "27-routine-shower" 4 routine-shower
  shoot "28-routine-shower-final" 1 routine-shower-final
  shoot "29-routine-shower-final-dimmed" 1 routine-shower-final -MariaDimmed YES
  shoot "30-routine-done" 3 routine-done
  shoot "31-routine-undo" 4 routine-undo
  shoot "32-routine-back" 4 routine-back
  shoot "33-routine-breathing-run" 4 routine-breathing-run
  shoot "34-routine-volume" 2 routine-volume -watch.volume 0.7
  shoot "35-routine-wrapup" 4 routine-wrapup
  shoot "36-theater-help" 3 theater-help
  # The Today page before the first session (an empty journal): Maria's still line, no zero counters.
  shoot "37-today-empty" 3 today-empty
  # One number per page: the breathing rhythm, a run's time and pulse pages, the summaries' pulse (from → to), mood
  # and fact pages (-MariaPage turns to the page; the pulse is made up – the simulator measures nothing).
  shoot "38-breathe-rhythm" 3 breathe-setup -MariaPage rhythm
  shoot "39-session-time" 5 session-breath -MariaPage time
  shoot "40-session-pulse" 5 session-breath -MariaPage pulse
  shoot "41-session-summary-pulse" 4 session-summary -MariaPage pulse
  shoot "42-session-summary-mood" 4 session-summary -MariaPage mood
  shoot "43-routine-pulse" 4 routine-plank -MariaPage pulse
  shoot "44-routine-summary-fact" 4 routine-summary -MariaPage fact-plank
  shoot "45-routine-summary-pulse" 4 routine-summary -MariaPage pulse
  shoot "46-routine-summary-more" 4 routine-summary -MariaPage more
  # The frame as the step's clock past the goal: the second lap and the record waiting on it.
  shoot "47-routine-plank-over" 4 routine-plank-over
  xcrun simctl shutdown "$udid" >/dev/null 2>&1 || true
done
ls -la "$out"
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
for frame in thread.get("frames", [])[:25]:
    image = images[frame["imageIndex"]].get("name", "?") if frame.get("imageIndex", -1) < len(images) else "?"
    print(" ", image, frame.get("symbol", "?")[:160])
PY2
  break
done
