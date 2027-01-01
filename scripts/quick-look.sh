#!/bin/bash
# Takes pictures of what is being worked on. Usage: quick-look.sh Kudari.app output-folder [screen ...]
# Without screens, it takes the ones of everything that is new.
set -euo pipefail
app=$1
out=$2
shift 2
id=com.kudari.ios
mkdir -p "$out"
device=$(xcrun simctl create kudari-look 'iPhone SE (3rd generation)')
xcrun simctl bootstatus "$device" -b >/dev/null
xcrun simctl install "$device" "$app"
xcrun simctl privacy "$device" grant location "$id"
xcrun simctl location "$device" set 30.2500,-97.7500
"$(dirname "$0")/test-photo.sh" "$device" "$id"

show() {
  xcrun simctl terminate "$device" "$id" 2>/dev/null || true
  SIMCTL_CHILD_KUDARI_SCREEN=$1 xcrun simctl launch "$device" "$id"
  sleep "$2"
  xcrun simctl io "$device" screenshot "$out/$3.png"
}
if [ $# -gt 0 ]; then
  n=0
  for screen in "$@"; do
    n=$((n + 1))
    show "$screen" 12 "$n-$screen"
  done
  exit
fi
show add-car 14 1-add-car
xcrun simctl io "$device" recordVideo --codec h264 "$out/squish.mp4" &
film=$!
sleep 1
show squish 22 2-squish
kill -INT "$film"
wait "$film" || true
show squish-edit 26 3-cut-out
show squish-wheels 26 4-wheels
show squish-done 28 5-garage
show garage 10 6-garage
show crew 10 8-crew
show crews 8 9-crews
show crew-code 8 10-crew-code
show start-crew 6 11-start-crew
show join-crew 6 11-join-crew
show trips 8 11-trips
show share-foil 8 16-share-foil
show share-holo 8 16-share-holo
show settings 6 12-settings
show guide 6 13-guide
show guide-page 6 14-guide-page
show voices 6 15-voices
xcrun simctl ui "$device" appearance dark
show squish 24 7-squish-dark
xcrun simctl spawn "$device" log show --last 5m --predicate 'process == "Kudari" AND (eventMessage CONTAINS "Kudari" OR eventMessage CONTAINS[c] "coreml")' 2>/dev/null | tail -30 > "$out/log.txt" || true
