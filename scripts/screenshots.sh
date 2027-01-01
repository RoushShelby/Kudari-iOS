#!/bin/bash
# Runs the simulator app on a made-up drive through downtown Austin and takes pictures of its
# screens. Fails when the app crashes. Usage: screenshots.sh Kudari.app output-folder [part ...]
# The parts don't need each other, so GitHub runs them at the same time. Without one, all of them run.
set -euo pipefail
app=$1
out=$2
shift 2
parts=${*:-drives garage looks}
id=com.kudari.ios
mkdir -p "$out"

# The simulated car follows real roads when the route server answers, else a straight line.
from=-97.7500,30.2500
to=-97.7350,30.2900
points=$(curl -fsS -m 20 -A 'Kudari build test' \
  "https://router.project-osrm.org/route/v1/driving/$from;$to?overview=full&geometries=geojson" |
  jq -r '.routes[0].geometry.coordinates[] | "\(.[1]),\(.[0])"' || true)
[ -n "$points" ] || points=$'30.2500,-97.7500\n30.2600,-97.7450\n30.2700,-97.7400\n30.2900,-97.7350'
count=$(wc -l <<<"$points")
stage="$(sed -n "$((count / 5 + 1))p" <<<"$points");$(sed -n "$((count / 2 + 1))p" <<<"$points")"

# shellcheck disable=SC2086
device=$(xcrun simctl create kudari-test "${KUDARI_DEVICE:-iPhone SE (3rd generation)}" ${KUDARI_RUNTIME:-})
xcrun simctl bootstatus "$device" -b
xcrun simctl install "$device" "$app"
xcrun simctl privacy "$device" grant location "$id"
"$(dirname "$0")/test-photo.sh" "$device" "$id"

# show <screen> <seconds to wait> <picture>
show() {
  xcrun simctl terminate "$device" "$id" 2>/dev/null || true
  SIMCTL_CHILD_KUDARI_SCREEN=$1 SIMCTL_CHILD_KUDARI_STAGE=$stage xcrun simctl launch "$device" "$id"
  sleep "$2"
  picture "$3"
}
picture() {
  xcrun simctl io "$device" screenshot "$out/$1.png"
  # Not `grep -q`: it stops reading early, which the pipe then counts as a failure.
  xcrun simctl spawn "$device" launchctl list | grep "$id" >/dev/null || { echo "The app is not running at $1"; exit 1; }
}
drive() {
  # shellcheck disable=SC2086
  xcrun simctl location "$device" start --speed="$1" --interval=1 $points
}

xcrun simctl location "$device" set 30.2500,-97.7500

# Drives, the stage and everything that is collected from them.
drives() {
  show plan 20 1-route
  drive 20
  show drive 40 2-drive
  xcrun simctl ui "$device" appearance dark
  sleep 12
  picture 3-drive-dark
  sleep 40
  xcrun simctl ui "$device" appearance light
  show trip 30 4-trip
  show graph 8 5-graph
  show trips 4 6-trips
  for file in share.png trip.gpx; do
    cp "$(xcrun simctl get_app_container "$device" "$id" data)/Documents/$file" "$out/" || echo "No $file"
  done
  drive 20
  show stage 70 7-stage
  sleep 100
  picture 8-stage-done
  show stage-replay 8 9-stage-replay
  show garage 8 15-garage
  show roads 20 17-roads
  show road 25 18-road
  show complete 14 39-complete
  show share 7 21-share
  show share-rally 7 22-share-rally
  show share-foil 7 54-share-foil
  show share-holo 7 55-share-holo
  xcrun simctl ui "$device" appearance dark
  show garage 5 30-garage-dark
  xcrun simctl ui "$device" appearance light
}

# The Garage, friends, crews and saved maps.
garage() {
  show add-car 6 16-add-car
  show squish 22 42-squish
  show squish-edit 26 43-cut-out
  show squish-wheels 26 44-wheels
  show squish-done 28 45-own-chibi
  show offline 30 19-offline-maps
  show pick-area 12 20-pick-area
  show swap 6 24-swap
  show binder 6 25-binder
  show card 6 26-card
  show my-card 6 27-my-card
  show crews 6 46-crews
  show crew 6 47-crew
  show crew-code 6 48-crew-code
  show start-crew 5 52-start-crew
  show join-crew 5 53-join-crew
  show card-back 7 40-card-back
  show customize 6 28-customize
}

# Settings, the glass and the looks of the map.
looks() {
  show setup 5 23-setup
  show places-page 5 58-places-page
  show settings 4 10-settings
  show choice 4 29-choice
  show guide 5 49-guide
  show guide-page 5 50-guide-page
  show voices 5 51-voices
  xcrun simctl ui "$device" content_size accessibility-large
  show settings 4 31-large-text
  show plan 14 32-drive-large-text
  xcrun simctl ui "$device" content_size large
  # The glass is easiest to see over the rally map, which this turns on.
  show lens 8 38-lens
  show solid 12 33-glass-off
  sleep 10
  show glass-page 12 34-glass-page
  sleep 6
  show glass-tinted 12 35-glass-tinted
  sleep 6
  show glass-clear 12 36-glass-clear
  sleep 6
  show glass-frosted 12 37-glass-frosted
  sleep 6
  show search 12 11-search
  show link 16 41-link
  show places 16 59-places
  show satellite 12 12-satellite
  drive 20
  show wide 30 13-wide
  show minimal 30 14-minimal-flat
  # Last, because the color stays.
  show recolor 12 56-recolor
  show recolor-drive 14 57-recolor-drive
}

for part in $parts; do "$part"; done

# The app can crash and be started again by iOS, which the check in `picture` would miss.
sleep 5
crashes=$(find ~/Library/Logs/DiagnosticReports -name 'Kudari*' 2>/dev/null || true)
[ -z "$crashes" ] || { echo "The app crashed: $crashes"; exit 1; }
