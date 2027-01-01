# Kudari for iPhone

An iPhone version of [Kudari](https://github.com/RoushShelby/Kudari), the touge-themed drive tracker for Android. It is a personal build for a jailbroken iPhone 6s on iOS 13.6.1, not an App Store app.

It records drives, also with the screen off, and shows them with stats, a speed graph and a replay. It finds places and gives spoken directions, warns over the speed limit, turns the map into a 3D rally world with pace notes in the Rally look and times rally stages. Drives and stages stay on the phone, and a backup from the Android app can be brought in under Trips. A backup made on the iPhone also holds the Garage, friends' cards, crews, stages, places and settings.

Every drive earns XP for the car in your Garage, and most for roads you haven't driven before. The Road Book collects the roads themselves: how twisty each one is and how much of it you've done. Map areas can be saved on Wi-Fi for driving without internet, under Settings.

A car in the Garage is a small toy-like one. Pick a ready-made car, or turn a photo of your own into one: the phone finds the car, cuts it out and squishes it, without sending the photo anywhere.

Cars also have cards. Two phones swap them by scanning each other's codes, without internet, and the codes are the same as in the Android app. Friends can also form a crew by scanning a code. There is no server: a crew's list spreads from phone to phone as its drivers scan each other, and it never holds where anyone is or drives. The codes are made to match the crews planned for the Android app, which has none in a release yet.

The controls are glass in the style of newer iPhones: they blur and bend the map behind them, catch the light when the phone is tilted, and can be changed under Settings, Glass. This uses parts of iOS that Apple doesn't document, which is another reason that it isn't an App Store app.

It ran at 60 frames a second on the iPhone 6s before the glass was added. Recording a real drive hasn't been tried there yet. Live traffic, and starting a drive while the app is closed, are only in the Android app.

## Install

You need AppSync Unified on the phone, from its official repo `https://cydia.akemi.ai`.

1. On the phone, download `Kudari.ipa` from the newest build on the Releases page.
2. Open it in Filza and tap Install.

From a Mac, `ideviceinstaller install ~/Downloads/Kudari.ipa` works too.

After the phone restarts, run checkra1n again before opening Kudari.

## Build it with Xcode

You need a Mac with Xcode and nothing else. The first time, Xcode downloads the map library, so be online.

1. On GitHub, tap Code, then Download ZIP, and open the file to unpack it.
2. Open `Kudari.xcodeproj` and wait until Xcode has loaded the packages.
3. Pick an iPhone simulator at the top and press Run.

To run it on your own iPhone:

1. In Xcode's settings, under Accounts, add your Apple Account. A free one is enough, but the app then stops opening after 7 days, until you press Run again.
2. Click Kudari at the top of the file list, open Signing & Capabilities and pick your name as the team. If Xcode says the bundle identifier is taken, change it to one of your own.
3. Connect the iPhone, pick it at the top and press Run. On the phone, allow your account under Settings, General, Device Management.

Which Xcode can do what:

| Xcode | Simulator | iPhone on iOS 13 or 14 | Newer iPhones |
| --- | --- | --- | --- |
| 15.0 to 15.4 | Yes | Yes, press Run | Yes, up to iOS 17 |
| 16.x | Yes | Builds the app, but can't start it on the phone | Yes, up to iOS 18 |
| 26 and 27 | Yes | No | Yes |

Xcode 15 needs macOS 13.5 or 14. Every change is built from a fresh download with Xcode 16.4, 26 and 27; GitHub no longer has Macs with Xcode 15. On a jailbroken iPhone, the install file above works without any of this.

If the install file is already on the phone, Xcode may refuse to replace it. Make a backup in Kudari's settings first, then delete the app and press Run again.

## Work on the code

The app is Swift and UIKit, for iOS 13 and newer.

- `App/` is the iPhone app.
- `KudariCore/` holds the driving rules, ported from Android along with their tests. Run them with `swift test --package-path KudariCore`.
- `scripts/screenshots.sh` runs the app on a simulated drive and takes the pictures that come with every build.
- `project.yml` describes the Xcode project. After adding or removing a file, run `scripts/xcodegen.sh` and commit `Kudari.xcodeproj` too.

MapLibre has to stay on version 6, because version 7 needs iOS 15.5.

## Credits

Map data © [OpenStreetMap](https://www.openstreetmap.org/copyright) contributors. Tiles by [OpenFreeMap](https://openfreemap.org/) © [OpenMapTiles](https://openmaptiles.org/), drawn with [MapLibre](https://maplibre.org/) (BSD 2-Clause). Pictures from Android phones are read with [libwebp](https://chromium.googlesource.com/webm/libwebp) (BSD 3-Clause). Fonts: Geist and Saira Condensed, under the SIL Open Font License (see `licenses/`).

## License

Kudari is free to use, and its source code is public so anyone can verify its privacy. It is **not** open source: all rights are reserved. You may read the code, and build it on your own device to check what it does, but you may not copy, modify, redistribute, sell, or use any part of it commercially or in another project without written permission. See [LICENSE](LICENSE).

That license covers Kudari's own code. Bundled libraries and fonts keep their own licenses, and map data and services have their own terms; see [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).
