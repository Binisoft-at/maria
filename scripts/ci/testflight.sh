#!/usr/bin/env bash
# Archive + upload to App Store Connect / TestFlight with automatic signing.
# Usage: scripts/ci/testflight.sh ios|macos
# Env: APPLE_TEAM_ID, ASC_KEY_ID, ASC_ISSUER_ID, ASC_KEY_P8 (contents of the .p8, raw or base64), BUILD_NUMBER
set -euo pipefail
platform="${1:?usage: testflight.sh ios|macos}"
case "$platform" in
  ios)   scheme=Maria-iOS;   dest='generic/platform=iOS' ;;
  macos) scheme=Maria-macOS; dest='generic/platform=macOS' ;;
  *) echo "unknown platform $platform"; exit 2 ;;
esac
: "${APPLE_TEAM_ID:?missing}" "${ASC_KEY_ID:?missing}" "${ASC_ISSUER_ID:?missing}" "${ASC_KEY_P8:?missing}"
build_number="${BUILD_NUMBER:-${GITHUB_RUN_NUMBER:-1}}"

key_dir="$HOME/private_keys"
mkdir -p "$key_dir"
key_path="$key_dir/AuthKey_${ASC_KEY_ID}.p8"
if printf '%s' "$ASC_KEY_P8" | grep -q "BEGIN PRIVATE KEY"; then
  printf '%s\n' "$ASC_KEY_P8" > "$key_path"
else
  printf '%s' "$ASC_KEY_P8" | base64 --decode > "$key_path"
fi
chmod 600 "$key_path"

auth=(-allowProvisioningUpdates
      -authenticationKeyPath "$key_path"
      -authenticationKeyID "$ASC_KEY_ID"
      -authenticationKeyIssuerID "$ASC_ISSUER_ID")

archive="build/$scheme.xcarchive"
export_dir="build/export-$platform"
mkdir -p build/logs

echo "Archiving $scheme (build $build_number)…"
set +e
xcodebuild archive -project Maria.xcodeproj -scheme "$scheme" -configuration Release \
  -destination "$dest" -archivePath "$archive" \
  -derivedDataPath build/DerivedData \
  DEVELOPMENT_TEAM="$APPLE_TEAM_ID" CODE_SIGN_STYLE=Automatic \
  CURRENT_PROJECT_VERSION="$build_number" \
  "${auth[@]}" > "build/logs/archive-$platform.log" 2>&1
status=$?
set -e
if command -v xcbeautify >/dev/null 2>&1; then xcbeautify --renderer github-actions --quiet < "build/logs/archive-$platform.log" || true; fi
if [ $status -ne 0 ]; then
  echo "==== ARCHIVE FAILED ===="
  grep -E "error:|Error|No profiles|Provisioning|signing" "build/logs/archive-$platform.log" | sort -u | head -80
  exit $status
fi

cat > build/ExportOptions-$platform.plist <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>method</key><string>app-store-connect</string>
  <key>destination</key><string>upload</string>
  <key>teamID</key><string>${APPLE_TEAM_ID}</string>
  <key>signingStyle</key><string>automatic</string>
  <key>uploadSymbols</key><true/>
  <key>manageAppVersionAndBuildNumber</key><false/>
</dict>
</plist>
PLIST

echo "Exporting + uploading to App Store Connect…"
set +e
xcodebuild -exportArchive -archivePath "$archive" \
  -exportOptionsPlist "build/ExportOptions-$platform.plist" \
  -exportPath "$export_dir" \
  "${auth[@]}" > "build/logs/export-$platform.log" 2>&1
status=$?
set -e
cat "build/logs/export-$platform.log" | tail -60
if [ $status -ne 0 ]; then
  echo "==== EXPORT/UPLOAD FAILED ===="
  grep -iE "error|failed|invalid" "build/logs/export-$platform.log" | sort -u | head -80
  exit $status
fi
echo "Uploaded $scheme build $build_number. It appears in TestFlight after processing (5–30 min)."
