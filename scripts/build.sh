#!/bin/bash
# Runs xcodebuild and shows its errors at the end. Usage: build.sh log-file xcodebuild-arguments
set -uo pipefail
log=$1
shift
mkdir -p "$(dirname "$log")"
if xcodebuild -project Kudari.xcodeproj -scheme Kudari "$@" build >"$log" 2>&1; then
  grep -E 'App/.*warning:' "$log" | sort -u
  tail -3 "$log"
else
  tail -20 "$log"
  grep -E 'error:' "$log" | sort -u
  exit 1
fi
