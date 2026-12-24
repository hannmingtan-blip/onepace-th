#!/bin/bash
set -o pipefail
bash prepare.sh || exit 1
xcodebuild clean build \
  -project OnePaceTH.xcodeproj \
  -scheme OnePaceTH \
  -configuration Release \
  -destination 'generic/platform=iOS' \
  -derivedDataPath build/DerivedData \
  CODE_SIGN_STYLE=Manual \
  CODE_SIGN_IDENTITY="" \
  CODE_SIGNING_REQUIRED=NO \
  CODE_SIGNING_ALLOWED=NO 2>&1 | tee build.log
status=${PIPESTATUS[0]}
if [ $status -ne 0 ]; then
  grep -E "error:|fatal error|Could not|failed" build.log | head -60 | while IFS= read -r line; do
    echo "::error::$line"
  done
  exit $status
fi
mkdir -p build/Payload
cp -R build/DerivedData/Build/Products/Release-iphoneos/OnePaceTH.app build/Payload/
cd build && zip -qr OnePaceTH-unsigned.ipa Payload
ls -lh OnePaceTH-unsigned.ipa
