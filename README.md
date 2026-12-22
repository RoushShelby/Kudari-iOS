# Kudari for iPhone

An iPhone version of [Kudari](https://github.com/RoushShelby/Kudari), the touge-themed drive tracker for Android. It is a personal build for a jailbroken iPhone 6s on iOS 13.6.1, not an App Store app.

**So far:** a first test build with the map, your position and your live speed. It doesn't record drives yet.

## Install

You need AppSync Unified on the phone, from its official repo `https://cydia.akemi.ai`.

1. On a Mac, download `Kudari.ipa` from the newest build on the Releases page.
2. Plug in the iPhone, unlock it and tap Trust if it asks.
3. In Terminal, run `brew install ideviceinstaller` once, then `ideviceinstaller install ~/Downloads/Kudari.ipa`.

After the phone restarts, run checkra1n again before opening Kudari.

## Build

The app is Swift and UIKit, for iOS 13 and newer.

- `App/` is the iPhone app.
- `KudariCore/` holds the driving rules, ported from Android along with their tests. Run them with `swift test --package-path KudariCore`.
- `project.yml` describes the Xcode project. Run `xcodegen` to create `Kudari.xcodeproj`.

Use Xcode 15.4 or 16.4. MapLibre has to stay on version 6, because version 7 needs iOS 15.5.

## Credits

Map data © [OpenStreetMap](https://www.openstreetmap.org/copyright) contributors. Tiles by [OpenFreeMap](https://openfreemap.org/) © [OpenMapTiles](https://openmaptiles.org/), drawn with [MapLibre](https://maplibre.org/) (BSD 2-Clause). Fonts: Geist and Saira Condensed, under the SIL Open Font License (see `licenses/`).

All rights reserved, see [LICENSE](LICENSE).
