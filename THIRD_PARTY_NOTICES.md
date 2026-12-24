# Third-Party Notices

Kudari for iPhone is built on open source software, open map data and public web services. This file lists them with their licenses and terms. Each one remains the property of its owners and is used under its own license, separate from Kudari's own [LICENSE](LICENSE).

## Libraries bundled in the app

| Component | License |
|---|---|
| [MapLibre Native for iOS](https://github.com/maplibre/maplibre-native) | BSD 2-Clause License, see [`licenses/MapLibre-BSD.txt`](licenses/MapLibre-BSD.txt) |
| [libwebp](https://chromium.googlesource.com/webm/libwebp), packaged by [SDWebImage](https://github.com/SDWebImage/libwebp-Xcode) | BSD 3-Clause License, see [`licenses/libwebp-BSD.txt`](licenses/libwebp-BSD.txt) |

## Fonts

| Font | License |
|---|---|
| [Geist](https://vercel.com/font) | SIL Open Font License 1.1, see [`licenses/Geist-OFL.txt`](licenses/Geist-OFL.txt) |
| [Saira Condensed](https://fonts.google.com/specimen/Saira+Condensed) | SIL Open Font License 1.1, see [`licenses/SairaCondensed-OFL.txt`](licenses/SairaCondensed-OFL.txt) |

## Map data and services

Kudari does not bundle map data. It requests it at runtime from these services, each under its own terms:

| Service | Used for | Credit and terms |
|---|---|---|
| [OpenStreetMap](https://www.openstreetmap.org/copyright) | Underlying map, road and place data | © OpenStreetMap contributors, [Open Database License (ODbL)](https://opendatacommons.org/licenses/odbl/) |
| [OpenFreeMap](https://openfreemap.org/) | Vector map tiles and map fonts | OpenFreeMap © [OpenMapTiles](https://openmaptiles.org/), data from OpenStreetMap |
| [Esri World Imagery](https://www.arcgis.com/home/item.html?id=10df2279f9684e4a9f6a7f08febac2a9) | Satellite imagery | Source: Esri, Maxar, Earthstar Geographics, and the GIS User Community. [Esri terms of use](https://www.esri.com/en-us/legal/terms/full-master-agreement) |
| Apple MapKit search | Place search | [Apple Maps terms of use](https://www.apple.com/legal/internet-services/maps/terms-en.html) |
| [Photon](https://photon.komoot.io/) by Komoot | Place search | Data © OpenStreetMap contributors |
| [OSRM](https://project-osrm.org/) | Driving routes | [OSRM demo server terms](https://github.com/Project-OSRM/osrm-backend/wiki/Demo-server) |
| [Valhalla](https://valhalla.github.io/valhalla/) (public server run by FOSSGIS) | Driving routes, including avoid tolls | Data © OpenStreetMap contributors; subject to the FOSSGIS server's usage terms |
| [Overpass API](https://overpass-api.de/) (overpass-api.de, maps.mail.ru, overpass.private.coffee, overpass.kumi.systems) | Speed limits | Data © OpenStreetMap contributors |
