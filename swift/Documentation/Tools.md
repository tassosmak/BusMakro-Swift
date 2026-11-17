# Tools

Scripts in `swift/tools/`. Python ones run with the system `python3` unless noted; data scripts write
JSON into `BusMakroApp/Shared/`, which is bundled with the app.

## Data builders

| Script | Writes | Run |
|---|---|---|
| `build_rail.py` | `Rail.json`: metro and tram stations, lines in order, timetables (weekday, Saturday, Sunday) | `python3 build_rail.py stasy_gtfs.zip ../BusMakroApp/Shared/Rail.json` (the zip from data.gov.gr) |
| `rail_shapes.py` | `RailShapes.json`: each metro/tram line's real track (OSM route relations), so trams don't cut across blocks | `python3 rail_shapes.py` |
| `station_exits.py` | `StationExits.json`, `StationLifts.json`, `StopAccess.json` (entrances, lifts, bus-stop wheelchair/shelter/bench/lighting/screen) | `python3 station_exits.py`; `--thessaloniki` for the `Thess*` files |
| `suburban_shapes.py` | `Suburban.json`: Proastiakos A1–A4 tracks and stations | `python3 suburban_shapes.py` |
| `thess_metro.py` | `ThessMetro.json` (and `ThessRail.json` with `as_rail`): Thessaloniki metro lines 1 and 2 | `python3 thess_metro.py` |

The OpenStreetMap scripts query Overpass with `curl` (Python's SSL failed against it). Data is
© OpenStreetMap contributors (ODbL).

## Builds and devices

| Tool | What it does |
|---|---|
| `busmakro_install.py` (`busmakro-install`) | Lists your BusMakro builds and installs one on a connected iPhone (menu, or `list`). |
| `busmakro_sim.py` (`busmakro-sim`) | Picks a version, builds it once and runs it in the iOS Simulator. |
| `make_sim_app.sh` | Makes "BusMakro Simulator.app" in /Applications that opens the simulator menu in Terminal. |
| `setup.py`, `launcher.py` | py2app bundle of the installer ("BusMakro Installer.app"). |
| `../builds/` | Archived builds the installer picks from. |

## Art

| Script | What it does |
|---|---|
| `icon_layers.py` | Draws the icon's foreground layers as SVG: central Athens's roads (from every line's route) and the bus. |
| `promo_video.py` | App Store promo videos (1080×1920, 30 fps) from the screenshots: `python3 promo_video.py en|el out.mp4`. |

## Day-to-day commands

```bash
# regenerate the Xcode project after adding or removing files
cd swift/BusMakroApp && xcodegen generate

# build for a connected iPhone
xcodebuild -project BusMakro.xcodeproj -scheme BusMakro -destination 'generic/platform=iOS' \
  -allowProvisioningUpdates build

# install the built app on a device
xcrun devicectl device install app --device <device-id> <DerivedData>/Build/Products/Debug-iphoneos/BusMakro.app
```
