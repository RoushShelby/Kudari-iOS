#!/bin/bash
# Puts a photo of a car into the simulator app, for trying out "Chibi my car". It is not part of the app:
# photo by stebbi66, CC BY 2.0, https://www.flickr.com/photos/28361207@N08/3679100484, from Open Images.
# Usage: test-photo.sh device app-id
set -euo pipefail
folder=$(xcrun simctl get_app_container "$1" "$2" data)/Documents
mkdir -p "$folder"
curl -fsS -m 60 --retry 3 -o "$folder/test-car.jpg" https://open-images-dataset.s3.amazonaws.com/validation/00b75a8487446cdd.jpg
