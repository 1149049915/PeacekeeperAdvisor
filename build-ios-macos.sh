#!/bin/bash
set -euo pipefail
if [[ "$(uname -s)" != "Darwin" ]]; then
  echo "ERROR: iOS IPA/TIPA must be built with Xcode on macOS. This script cannot build iOS apps on Linux." >&2
  exit 2
fi
if ! command -v xcodebuild >/dev/null 2>&1; then
  echo "ERROR: xcodebuild not found. Install Xcode and its command line tools first." >&2
  exit 2
fi
xcodebuild -project PeacekeeperAdvisor.xcodeproj -scheme PeacekeeperAdvisor -configuration Release -destination 'generic/platform=iOS' -archivePath build/PeacekeeperAdvisor.xcarchive archive
cat <<'MSG'
Archive created. Exporting an IPA requires a correctly configured ExportOptions.plist,
Apple signing identity/team, and provisioning setup. No IPA is claimed by this script.
MSG
