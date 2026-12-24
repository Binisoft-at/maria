#!/usr/bin/env bash
# Unsigned compile check. Usage: scripts/ci/build.sh ios|macos|watch
set -euo pipefail
platform="${1:?usage: build.sh ios|macos|watch}"
case "$platform" in
  ios)   scheme=Maria-iOS;   dest='generic/platform=iOS Simulator' ;;
  macos) scheme=Maria-macOS; dest='generic/platform=macOS' ;;
  watch) scheme=MariaWatch;  dest='generic/platform=watchOS Simulator' ;;
  *) echo "unknown platform $platform"; exit 2 ;;
esac
mkdir -p build/logs
log="build/logs/$platform.log"
set +e
xcodebuild -project Maria.xcodeproj -scheme "$scheme" -destination "$dest" -skipMacroValidation -skipPackagePluginValidation \
  -derivedDataPath build/DerivedData \
  CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO CODE_SIGN_IDENTITY="" \
  OTHER_SWIFT_FLAGS='$(inherited) -continue-building-after-errors' \
  build > "$log" 2>&1
status=$?
set -e
if command -v xcbeautify >/dev/null 2>&1; then
  xcbeautify --renderer github-actions --quiet < "$log" || true
fi
echo "::group::Errors ($platform)"
grep -E "error:|fatal error|\*\* BUILD FAILED" "$log" | sort -u | head -200 || true
echo "::endgroup::"
echo "==== RESULT ($platform) ===="
grep -E "\*\* BUILD (SUCCEEDED|FAILED) \*\*" "$log" | tail -1 || true
echo "Swift compile steps per target:"
grep -E "^SwiftCompile normal" "$log" | grep -oE "in target '[^']+'" | sort | uniq -c || true
echo "==== WARNINGS ($platform, unique, first 60) ===="
grep -E "^/.*warning:" "$log" | sed -E 's#^.*/(App|Shared|WatchWidgets|Watch|Widgets|Packages|Vendor)/#\1/#' | sort -u | head -60 || true
echo "==== ERROR SUMMARY ($platform) ===="
grep -E "^/.*error:" "$log" | sed -E 's#^.*/(App|Shared|WatchWidgets|Watch|Widgets|Packages|Vendor)/#\1/#' | sort -u | head -150 || true
exit $status
