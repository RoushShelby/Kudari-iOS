#!/bin/bash
# Makes Kudari.xcodeproj and App/Info.plist from project.yml. Needed after adding or removing a file. Homebrew has no ready-made XcodeGen for the Intel ones
# and takes 7 minutes to build it.
set -euo pipefail
folder=$(mktemp -d)
curl -fsSL --retry 3 -o "$folder/xcodegen.zip" https://github.com/yonaskolb/XcodeGen/releases/download/2.44.1/xcodegen.zip
echo "a2e905fb68446e9bb4008cdfe2e13e3f176d0cbcca828b71770f8e53fca91b73  $folder/xcodegen.zip" | shasum -a 256 -c
unzip -q "$folder/xcodegen.zip" -d "$folder"
"$folder/xcodegen/bin/xcodegen"
