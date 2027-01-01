#!/bin/bash
# Installs an older version, saves things in it, puts the new version over it and checks that
# everything is still there. Usage: update-test.sh Old.app New.app output-folder
set -euo pipefail
old=$1
new=$2
out=$3
id=com.kudari.ios
mkdir -p "$out"
points=$'30.2500,-97.7500\n30.2600,-97.7450\n30.2700,-97.7400\n30.2900,-97.7350'

device=$(xcrun simctl create kudari-update 'iPhone SE (3rd generation)')
xcrun simctl bootstatus "$device" -b >/dev/null
xcrun simctl install "$device" "$old"
xcrun simctl privacy "$device" grant location "$id"
files() { xcrun simctl get_app_container "$device" "$id" data; }

# show <screen or nothing> <seconds to wait> <picture>
show() {
  xcrun simctl terminate "$device" "$id" 2>/dev/null || true
  if [ -n "$1" ]; then
    SIMCTL_CHILD_KUDARI_SCREEN=$1 SIMCTL_CHILD_KUDARI_STAGE='30.2600,-97.7450;30.2700,-97.7400' xcrun simctl launch "$device" "$id"
  else
    xcrun simctl launch "$device" "$id"
  fi
  sleep "$2"
  xcrun simctl io "$device" screenshot "$out/$3.png"
  xcrun simctl spawn "$device" launchctl list | grep "$id" >/dev/null || { echo "The app is not running at $3"; exit 1; }
}
drive() {
  # shellcheck disable=SC2086
  xcrun simctl location "$device" start --speed="$1" --interval=1 $points
}
# What is on the phone, with the app closed.
keep() {
  xcrun simctl terminate "$device" "$id" 2>/dev/null || true
  sleep 3
  rm -rf "$1"
  mkdir -p "$1"
  cp -R "$(files)/Library/Application Support/" "$1/files"
  cp "$(files)/Library/Preferences/$id.plist" "$1/settings.plist"
}

xcrun simctl location "$device" set 30.2500,-97.7500
sleep 2
drive 20
show drive 100 old-1-drive
drive 20
show stage 120 old-2-stage
show garage 8 old-3-garage
xcrun simctl terminate "$device" "$id"
# A car that is a photo, as older versions saved one.
python3 - "$(files)/Library/Application Support/garage" "$out/old-3-garage.png" <<'PY'
import json, subprocess, sys
folder, picture = sys.argv[1:]
garage = json.load(open(folder + "/garage.json"))
garage["cars"].append({"id": "PHOTO-CAR", "name": "Test photo", "presetKey": "", "backgroundKey": "garage", "createdAtMs": 1})
json.dump(garage, open(folder + "/garage.json", "w"))
subprocess.run(["sips", "-s", "format", "jpeg", picture, "--out", folder + "/PHOTO-CAR.jpg"], check=True, stdout=subprocess.DEVNULL)
PY
show trips 6 old-4-trips
keep "$out/before"

xcrun simctl install "$device" "$new"
# The new version as the driver opens it, then the screens with old things in them.
show '' 10 new-1-first-start
show trips 8 new-2-trips
show garage 8 new-3-garage
show stages 6 new-4-stages
show trip 20 new-5-trip
keep "$out/after"

python3 "$(dirname "$0")/update-check.py" "$out/before" "$out/after"
rm -rf "$out/before" "$out/after"
crashes=$(find ~/Library/Logs/DiagnosticReports -name 'Kudari*' 2>/dev/null || true)
[ -z "$crashes" ] || { echo "The app crashed: $crashes"; exit 1; }
