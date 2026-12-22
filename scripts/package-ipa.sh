#!/bin/bash
# Turns a built Kudari.app into an IPA with a throwaway (ad hoc) signature.
# A jailbroken iPhone with AppSync Unified installs it; a normal iPhone won't.
# Usage: scripts/package-ipa.sh path/to/Kudari.app out.ipa
set -euo pipefail
app="$1"
out="$(cd "$(dirname "$2")" && pwd)/$(basename "$2")"
work="$(mktemp -d)"
mkdir "$work/Payload"
cp -R "$app" "$work/Payload/Kudari.app"
for framework in "$work/Payload/Kudari.app/Frameworks/"*; do
  [ -e "$framework" ] && codesign --force --sign - --timestamp=none "$framework"
done
codesign --force --sign - --timestamp=none "$work/Payload/Kudari.app"
codesign --verify --deep --strict "$work/Payload/Kudari.app"
rm -f "$out"
(cd "$work" && zip -qry "$out" Payload)
rm -rf "$work"
