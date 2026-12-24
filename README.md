# Kudari for iPhone

An iPhone version of [Kudari](https://github.com/RoushShelby/Kudari), the touge-themed drive tracker for Android. It is a personal build for a jailbroken iPhone 6s on iOS 13.6.1, not an App Store app.

It records drives, also with the screen off, and shows them with stats, a speed graph and a replay. It finds places and gives spoken directions, warns over the speed limit, turns the map into a 3D rally world with pace notes in the Rally look and times rally stages. Drives and stages stay on the phone, and a backup from the Android app can be brought in under Trips.

Every drive earns XP for the car in your Garage, and most for roads you haven't driven before. The Road Book collects the roads themselves: how twisty each one is and how much of it you've done. Map areas can be saved on Wi-Fi for driving without internet, under Settings.

Cars also have cards. Two phones swap them by scanning each other's codes, without internet, and the codes are the same as in the Android app.

The controls are glass in the style of newer iPhones: they blur and bend the map behind them, catch the light when the phone is tilted, and can be changed under Settings, Glass. This uses parts of iOS that Apple doesn't document, which is another reason that it isn't an App Store app.

It ran at 60 frames a second on the iPhone 6s before the glass was added. Recording a real drive hasn't been tried there yet. Live traffic, and starting a drive while the app is closed, are only in the Android app.

## Install

You need AppSync Unified on the phone, from its official repo `https://cydia.akemi.ai`.

1. On the phone, download `Kudari.ipa` from the newest build on the Releases page.
2. Open it in Filza and tap Install.

From a Mac, `ideviceinstaller install ~/Downloads/Kudari.ipa` works too.

After the phone restarts, run checkra1n again before opening Kudari.

## Build

The app is Swift and UIKit, for iOS 13 and newer.

- `App/` is the iPhone app.
- `KudariCore/` holds the driving rules, ported from Android along with their tests. Run them with `swift test --package-path KudariCore`.
- `scripts/screenshots.sh` runs the app on a simulated drive and takes the pictures that come with every build.
- `project.yml` describes the Xcode project. Run `xcodegen` to create `Kudari.xcodeproj`.

Use Xcode 15.4 or 16.4. MapLibre has to stay on version 6, because version 7 needs iOS 15.5.

## Credits

Map data © [OpenStreetMap](https://www.openstreetmap.org/copyright) contributors. Tiles by [OpenFreeMap](https://openfreemap.org/) © [OpenMapTiles](https://openmaptiles.org/), drawn with [MapLibre](https://maplibre.org/) (BSD 2-Clause). Pictures from Android phones are read with [libwebp](https://chromium.googlesource.com/webm/libwebp) (BSD 3-Clause). Fonts: Geist and Saira Condensed, under the SIL Open Font License (see `licenses/`).

## License

Kudari is free to use, and its source code is public so anyone can verify its privacy. It is **not** open source: all rights are reserved. You may read the code, and build it on your own device to check what it does, but you may not copy, modify, redistribute, sell, or use any part of it commercially or in another project without written permission. See [LICENSE](LICENSE).

That license covers Kudari's own code. Bundled libraries and fonts keep their own licenses, and map data and services have their own terms; see [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).
