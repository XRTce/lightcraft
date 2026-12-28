#!/usr/bin/env bash
# Run the app's unit and UI tests on an iPad simulator; screenshots land in build/screenshots. macOS only.
set -euo pipefail
cd "$(dirname "$0")/.."
device=${SIMULATOR:-iPad Air 13-inch (M4)}
rm -rf build/tests.xcresult build/screenshots
status=0
xcodebuild test -project App/LightCraftPad.xcodeproj -scheme LightCraftPad \
  -destination "platform=iOS Simulator,name=$device" -derivedDataPath build/DerivedData \
  -resultBundlePath build/tests.xcresult CODE_SIGNING_ALLOWED=NO -quiet || status=$?
xcrun xcresulttool export attachments --path build/tests.xcresult --output-path build/screenshots || true
exit $status
