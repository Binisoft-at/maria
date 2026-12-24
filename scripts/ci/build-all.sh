#!/usr/bin/env bash
# Builds every platform even if one fails, then reports all errors at once.
set -uo pipefail
defaults write com.apple.dt.Xcode IDEBuildingContinueBuildingAfterErrors -bool YES || true
status=0
for platform in ios macos; do
  echo "::group::Build $platform"
  scripts/ci/build.sh "$platform" || status=1
  echo "::endgroup::"
done
echo "=================== ALL ERRORS ==================="
cat build/logs/*.log 2>/dev/null | grep -E "^/.*error:" | sed -E 's#^.*/(App|Shared|WatchWidgets|Watch|Widgets|Packages|Vendor)/#\1/#' | sort -u | head -200
exit $status
