#!/bin/bash
set -o pipefail
mkdir -p Sources/Resources/thai
unzip -o thai-subs.zip -d Sources/Resources/thai
count=$(ls Sources/Resources/thai/*.ass 2>/dev/null | wc -l)
if [ "$count" -lt 100 ]; then echo "::error::Thai subs missing: $count"; exit 1; fi
echo "Thai ASS files: $(ls Sources/Resources/thai | wc -l)"
brew install xcodegen
xcodegen generate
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
