#!/bin/bash
set -o pipefail
mkdir -p Sources/Resources/thai
unzip -o thai-subs.zip -d Sources/Resources/thai || true
echo "Thai ASS files: $(ls Sources/Resources/thai | wc -l)"
brew install xcodegen
xcodegen generate
cat > Podfile <<'POD'
platform :ios, '16.0'
target 'OnePaceTH' do
  use_frameworks!
  pod 'MobileVLCKit', '3.7.5'
end
POD
pod install 2>&1 | tee pod.log
if [ ! -d OnePaceTH.xcworkspace ]; then grep -iE 'error|\[!\]|warn' pod.log | head -40 | while IFS= read -r l; do echo "::error::$l"; done; ls -la; exit 1; fi
xcodebuild clean build \
  -workspace OnePaceTH.xcworkspace \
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
