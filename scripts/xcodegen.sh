#!/bin/bash
# Makes Kudari.xcodeproj and App/Info.plist from project.yml. Run it on a Mac after adding,
# renaming or removing a file. It needs no Homebrew: it downloads XcodeGen to a temporary folder.
set -euo pipefail
folder=$(mktemp -d)
curl -fsSL --retry 3 -o "$folder/xcodegen.zip" https://github.com/yonaskolb/XcodeGen/releases/download/2.44.1/xcodegen.zip
echo "a2e905fb68446e9bb4008cdfe2e13e3f176d0cbcca828b71770f8e53fca91b73  $folder/xcodegen.zip" | shasum -a 256 -c
unzip -q "$folder/xcodegen.zip" -d "$folder"
"$folder/xcodegen/bin/xcodegen"
# This XcodeGen always writes the format of Xcode 16. The project uses nothing newer than Xcode 15
# knows, the last one that can run apps on iOS 13 phones, so it can say so.
sed -i '' -e 's/objectVersion = 77;/objectVersion = 60;/' -e 's/preferredProjectObjectVersion = 77;/preferredProjectObjectVersion = 60;/' \
  Kudari.xcodeproj/project.pbxproj
