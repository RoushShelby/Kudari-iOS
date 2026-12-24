#!/bin/bash
# Makes Kudari.xcodeproj and App/Info.plist from project.yml. Run it on a Mac after adding,
# renaming or removing a file. It needs no Homebrew: it downloads XcodeGen to a temporary folder.
set -euo pipefail
folder=$(mktemp -d)
curl -fsSL --retry 3 -o "$folder/xcodegen.zip" https://github.com/yonaskolb/XcodeGen/releases/download/2.44.1/xcodegen.zip
echo "a2e905fb68446e9bb4008cdfe2e13e3f176d0cbcca828b71770f8e53fca91b73  $folder/xcodegen.zip" | shasum -a 256 -c
unzip -q "$folder/xcodegen.zip" -d "$folder"
"$folder/xcodegen/bin/xcodegen"
