#!/bin/bash
# usage: test.sh "iPhone 17 Pro,OS=26.2"   [one test]   (screenshots go to build/shots)
set -o pipefail
bash prepare.sh || exit 1
mkdir -p build/shots
TEST_RUNNER_SHOTS="$PWD/build/shots" xcodebuild test \
  -project OnePaceTH.xcodeproj -scheme OnePaceTH \
  -destination "platform=iOS Simulator,name=$1" \
  -skip-testing:ScreenTests/ScreenTests/testBrowse -skip-testing:ScreenTests/ScreenTests/testPlayer \
  -derivedDataPath build/DerivedData \
  CODE_SIGNING_ALLOWED=YES CODE_SIGN_IDENTITY=- 2>&1 | tee build.log \
  | grep -E "error:|warning: .*Sources|STARTUP|SUBTITLE|POSITION|Test Case|\*\* TEST"
exit "${PIPESTATUS[0]}"
