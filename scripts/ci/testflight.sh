#!/usr/bin/env bash
# Archive + upload to App Store Connect / TestFlight with automatic signing.
# Usage: scripts/ci/testflight.sh ios|macos
# Env: APPLE_TEAM_ID, ASC_KEY_ID, ASC_ISSUER_ID, ASC_KEY_P8 (contents of the .p8, raw or base64), BUILD_NUMBER,
#      FEEDBACK_GITHUB_TOKEN (optional: lets the build send test notes to the inbox, docs/TEST_FEEDBACK.md)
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

# --- Per-run development certificate (see scripts/ci/asc_cert.py for why) -------------
work="${RUNNER_TEMP:-/tmp}/maria-signing-$platform"
rm -rf "$work"; mkdir -p "$work"
python3 -m venv "$work/venv"
"$work/venv/bin/pip" install --quiet --disable-pip-version-check pyjwt cryptography
export ASC_KEY_PATH="$key_path"
"$work/venv/bin/python" scripts/ci/asc_cert.py create "$work/cert"
cert_id=$(cat "$work/cert/cert_id")
p12_password=$(cat "$work/cert/p12_password")

keychain="$work/ci.keychain-db"
keychain_password=$(uuidgen)
original_keychains=$(security list-keychains -d user | tr -d '"' | xargs)

cleanup() {
  echo "Cleaning up signing material…"
  "$work/venv/bin/python" scripts/ci/asc_cert.py revoke "$cert_id" || echo "::warning::Could not revoke CI certificate $cert_id – revoke it in the developer portal."
  security list-keychains -d user -s $original_keychains || true
  security delete-keychain "$keychain" || true
  rm -rf "$work/cert"
  rm -f Config/Feedback.xcconfig
}
trap cleanup EXIT

security create-keychain -p "$keychain_password" "$keychain"
security set-keychain-settings -lut 21600 "$keychain"
security unlock-keychain -p "$keychain_password" "$keychain"
security import "$work/cert/identity.p12" -k "$keychain" -P "$p12_password" -f pkcs12 -T /usr/bin/codesign -T /usr/bin/security -T /usr/bin/productbuild
security set-key-partition-list -S apple-tool:,apple:,codesign: -s -k "$keychain_password" "$keychain" > /dev/null
# Apple WWDR G3 intermediate so the new certificate chains to a trusted root.
curl -fsSL -o "$work/AppleWWDRCAG3.cer" https://www.apple.com/certificateauthority/AppleWWDRCAG3.cer \
  && security import "$work/AppleWWDRCAG3.cer" -k "$keychain" -T /usr/bin/codesign > /dev/null 2>&1 || true
security list-keychains -d user -s "$keychain" $original_keychains
security default-keychain -d user -s "$keychain"
echo "Signing identities available:"
security find-identity -v -p codesigning "$keychain" | sed -E 's/[0-9A-F]{40}/<hash>/'
# ---------------------------------------------------------------------------------------

auth=(-allowProvisioningUpdates
      -authenticationKeyPath "$key_path"
      -authenticationKeyID "$ASC_KEY_ID"
      -authenticationKeyIssuerID "$ASC_ISSUER_ID")

# Test feedback inbox: the token goes in through a git-ignored xcconfig (hex, never on the command line – xcodebuild
# prints its command line into the archive log, and the logs are uploaded as an artifact).
if [ -n "${FEEDBACK_GITHUB_TOKEN:-}" ]; then
  printf 'MARIA_FEEDBACK_TOKEN = %s\n' "$(printf '%s' "$FEEDBACK_GITHUB_TOKEN" | od -An -v -tx1 | tr -d ' \n')" > Config/Feedback.xcconfig
  echo "Test feedback: this build can send to the inbox."
else
  rm -f Config/Feedback.xcconfig
  echo "Test feedback: no FEEDBACK_GITHUB_TOKEN secret – the build only exports."
fi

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
