<p align="center"><img src="resources/icon.png" width="128" alt="BusMakro icon"></p>

# BusMakro

Athens buses, trolleys, metro and tram, live, for **iPhone and Mac**, in Greek or English. Open it and
it shows the stops around you. Tap one to see every line that stops there and when the next bus comes,
with the buses moving on the map. Plan a trip, follow it on the Lock Screen, and get a tap when your
bus is close.

The native SwiftUI app for iPhone and Mac, built with Apple Maps (MapKit). The original Python/AppKit
Mac app lives in [tassosmak/BusMakro](https://github.com/tassosmak/BusMakro).

[Privacy Policy](https://tassosmak.github.io/BusMakro-Swift/privacy.html) · [Support](mailto:amakrostergios@icloud.com)

## Features

### Buses
- **Stops near you.** The home screen lists the closest stops and shows them on the map. Pan the map and
  every stop in view appears; zoomed far out, only your favourites stay.
- **Every line at a stop**, soonest first: OASA's live prediction (green), or the timetable time when no
  bus is out yet (orange). "Last bus today" when it is. Your favourite lines come first.
- **Live buses on the map**, gliding along the road between GPS fixes, with a heading arrow.
- **Line view** with three tabs:
  - **Arrivals:** buses heading to your stop with a countdown and how many stops away.
  - **Route:** every stop in order with the buses between them; temporary routes and stops not served
    today are marked.
  - **Timetable:** departures for any day (days with the same timetable share a tab).
- **Follow a bus** (⌖) and **bus alerts** (🔔): a notification when your bus is 1, 2, 3 or 5 stops away,
  "wake me" one stop before yours, and a **Live Activity** on the Lock Screen and in the Dynamic Island
  with the minutes, your walk, "Leave now", the next bus as backup, and a map of the route to your stop.

### Metro and tram
- Lines M1–M3 and the tram on the map (trams along their real tracks), stations you can tap for their
  next trains, entrances and lifts from OpenStreetMap.
- **Metro map:** STASY's network map, zoomable.
- Timetables are built in from STASY's GTFS feed, so they work offline.

### Trip planner
- From where you are (or anywhere) to any stop, station, address or place, by bus, trolley, metro and
  tram, with up to two changes; the first wait is the real next arrival. Long-press the map to plan a
  trip there.
- Bus / Metro / Tram filters, sorting (fastest, fewest changes, least walking), fares (90-minute ticket,
  airport fares, the €4.10 daily cap paying by card), saved and recent trips, sharing.
- **Trip map:** the trip step by step with walking directions, which side of the street the stop is
  on, and Look Around.
- **Follow This Trip:** a Live Activity that steps through the trip and buzzes before each change.

### Service notices
- OASA's and STASY's notices under ⚠, on affected lines and planned trips, as a list or a 14-day
  calendar. Notifications for strikes and your lines. Swipe away what doesn't affect you.

### Favourites and sync
- Favourite **stops and lines**, nicknames, Home and Work, saved trips — on all your devices through
  **iCloud**.

### iPhone integrations
- **Siri and Shortcuts**, **Spotlight**, **Control Center** buttons (iOS 18), **Home Screen widgets**,
  home-screen quick actions, and `busmakro://` links (share a stop, a bus or a trip).

### Comfort and accessibility
- Works offline: routes, stops, timetables, notices and the last arrivals seen.
- Liquid Glass on iOS 26; solid with Reduce Transparency or Increase Contrast.
- VoiceOver throughout, Dynamic Type up to the largest sizes, Reduce Motion, lighter animations in Low
  Power Mode. Apple's accessibility audit passes on every main screen.
- A What's New screen after each update.

### Experiments (Debug builds, behind feature flags)
- **Thessaloniki:** buses, metro lines 1 and 2, OSETH's notices and fares.
- **Other Greek cities** from citybus.gr (Patras, Heraklion, Larissa…).
- **Proastiakos** with live Hellenic Train trains; cancelled runs in the timetable.

## Building

Needs Xcode and [XcodeGen](https://github.com/yonaskolb/XcodeGen):

```bash
brew install xcodegen
```

```bash
cd swift/BusMakroApp && xcodegen generate
```

Then open `swift/BusMakroApp/BusMakro.xcodeproj` and run the **BusMakro** scheme. One target builds the
app; the widget extension holds the Live Activities, Home Screen widget and Control Center buttons.
Debug builds have a Debug menu (☰ → Debug) with feature flags and test tools; Release builds leave it out.

The data layer is a Swift package that builds with the command-line tools alone:

```bash
cd swift/BusMakroKit && swift test && swift run busmakro-check
```

## Documentation

| Document | What's in it |
|---|---|
| [Architecture](swift/Documentation/Architecture.md) | How the code is organised, state, screens, the map, refreshes, cities, alerts, storage |
| [Data sources](swift/Documentation/DataSources.md) | Every API and bundled file, fares, and how to rebuild the data |
| [Feature flags](swift/Documentation/FeatureFlags.md) | How flags work and what each one does |
| [Testing](swift/Documentation/Testing.md) | Unit tests, `busmakro-check`, the accessibility audit |
| [Tools](swift/Documentation/Tools.md) | Data builders, install and simulator tools, art scripts |
| [Releasing](swift/Documentation/Releasing.md) | The release checklist and the AppStore folder |
| [BusMakroKit](swift/BusMakroKit/README.md) | The data package, file by file |
| [Roadmap](swift/AppStore/roadmap.md) | What each version brings |

## Project structure

| Folder | What's in it |
|---|---|
| `swift/BusMakroKit/` | The data layer (Swift package): clients, models, timetables, stop index, trip planner, bus movement, notices |
| `swift/BusMakroApp/Shared/` | The app: map, panel, stop/line/station screens, trip planner, alerts, settings, Siri, iCloud |
| `swift/BusMakroApp/Activity/` | Shared by the app and the widget extension: Live Activity attributes, widget data and faces |
| `swift/BusMakroApp/Widgets/` | The widget extension: Live Activities, Home Screen widget, Control Center |
| `swift/BusMakroApp/UITests/` | The accessibility audit |
| `swift/tools/` | Data builders, build installers, art scripts |
| `swift/AppStore/` | Roadmap, store text, screenshots, promo |
| `swift/Documentation/` | The documents above |
| `docs/` | The website: support page and privacy policy (GitHub Pages) |

## Where the data comes from

| Source | Used for |
|---|---|
| OASA telematics (`telematics.oasa.gr/api/`) | Stops, lines at a stop, official predictions, routes, timetables |
| [athens-transit-rt](https://github.com/angelospk/athens-transit-rt) (`transit.haroldpoi.dev`) | Live bus positions, speed, delay and trip; lines and road shapes |
| OASA announcements, STASY news page | Service notices and strikes |
| STASY GTFS (data.gov.gr) | Metro and tram stations, lines and timetables, built in |
| OpenStreetMap | Tram tracks, station entrances and lifts, bus-stop accessibility |
| Apple Maps (MapKit) | The map, place search, walking directions, Look Around |

Details, including the experiments' sources, in [Data sources](swift/Documentation/DataSources.md).

## Privacy

BusMakro collects no personal data: no accounts, analytics, ads or tracking. Location is used only on
the device; favourites sync through your own iCloud. Read the
[privacy policy](https://tassosmak.github.io/BusMakro-Swift/privacy.html).

## Credits

- **[athens-transit-rt](https://github.com/angelospk/athens-transit-rt)** by [@angelospk](https://github.com/angelospk) (MIT License): the live bus API and static line data. It is a Go port of **[athens-gtfs-realtime](https://github.com/foivospro/athens-gtfs-realtime)** by [@foivospro](https://github.com/foivospro).
- **[OASA](https://www.oasa.gr/)**: the bus data and official arrival predictions.
- **[STASY](https://www.stasy.gr/)**: the metro and tram timetables, notices and the network map.
- **[OpenStreetMap](https://www.openstreetmap.org/copyright)** contributors (ODbL): tracks, entrances, lifts and accessibility.

This is an unofficial project. It is not affiliated with or endorsed by OASA, OSY or STASY.
