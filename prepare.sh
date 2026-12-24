#!/bin/bash
# Unpacks the subtitles and generates the Xcode project.
set -o pipefail
mkdir -p Sources/Resources/thai
unzip -o thai-subs.zip -d Sources/Resources/thai
count=$(ls Sources/Resources/thai/*.ass 2>/dev/null | wc -l)
if [ "$count" -lt 100 ]; then echo "::error::Thai subs missing: $count"; exit 1; fi
echo "Thai ASS files: $(ls Sources/Resources/thai | wc -l)"
brew install xcodegen
xcodegen generate
