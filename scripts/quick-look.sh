#!/bin/bash
# Takes a few pictures of the glass over the map. Usage: quick-look.sh Kudari.app output-folder
set -euo pipefail
app=$1
out=$2
id=com.kudari.ios
mkdir -p "$out"
device=$(xcrun simctl create kudari-look 'iPhone SE (3rd generation)')
xcrun simctl bootstatus "$device" -b >/dev/null
xcrun simctl install "$device" "$app"
xcrun simctl privacy "$device" grant location "$id"
xcrun simctl location "$device" set 30.2500,-97.7500

show() {
  xcrun simctl terminate "$device" "$id" 2>/dev/null || true
  SIMCTL_CHILD_KUDARI_SCREEN=$1 xcrun simctl launch "$device" "$id"
  sleep "$2"
  xcrun simctl io "$device" screenshot "$out/$3.png"
}
show plan 25 1-liquid
show lens 12 2-lens
xcrun simctl ui "$device" appearance dark
sleep 4
xcrun simctl io "$device" screenshot "$out/3-dark.png"
xcrun simctl ui "$device" appearance light
show glass-page 14 4-page
sleep 5
show glass-clear 12 5-clear
sleep 6
show glass-frosted 12 6-frosted
sleep 6
show satellite 14 7-satellite
