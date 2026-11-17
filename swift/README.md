# BusMakro for iPhone and Mac (SwiftUI)

The developer's guide. For what the app does, see the [README at the top](../README.md).

## Start here

```bash
brew install xcodegen
cd swift/BusMakroApp && xcodegen generate && open BusMakro.xcodeproj
```

Run the **BusMakro** scheme on a simulator or your iPhone. For the data layer alone:

```bash
cd swift/BusMakroKit && swift test
```

## Folders

| Folder | What |
|---|---|
| [`BusMakroKit/`](BusMakroKit/README.md) | Data and logic, no UI (Swift package) |
| `BusMakroApp/Shared/` | The app target |
| `BusMakroApp/Activity/` | Code shared with the widget extension |
| `BusMakroApp/Widgets/` | Live Activities, Home Screen widget, Control Center |
| `BusMakroApp/UITests/` | The accessibility audit |
| `BusMakroApp/project.yml` | The XcodeGen spec (the `.xcodeproj` is generated from it) |
| [`tools/`](tools/README.md) | Data builders, installers, art |
| `AppStore/` | Roadmap, store text, screenshots |
| `builds/` | Archived builds for the installer |
| `Documentation/` | The guides below |

## Guides

1. [Architecture](Documentation/Architecture.md): the two halves, `Model` and the screen states, the
   map's moving buses, refreshes and offline, cities, alerts and Live Activities, storage and iCloud.
2. [Data sources](Documentation/DataSources.md): OASA, athens-transit-rt, STASY, OpenStreetMap,
   Thessaloniki, citybus.gr, fares.
3. [Feature flags](Documentation/FeatureFlags.md): how to add one, and every flag.
4. [Testing](Documentation/Testing.md): unit tests, `busmakro-check`, the accessibility audit (must pass).
5. [Tools](Documentation/Tools.md): rebuilding bundled data, installing builds.
6. [Releasing](Documentation/Releasing.md): the checklist.

## The app's files (`BusMakroApp/Shared`)

| File | What |
|---|---|
| `BusMakroApp.swift` | The app's entry point: picks the city, sets up notifications and background refresh |
| `ContentView.swift` | The main screen: map, top bar, round buttons, panel, sheets; map annotations; `BusMarker` |
| `Model.swift` | The app's state across screens (see Architecture) |
| `StopScreen.swift` | The open stop's state and loading |
| `LineScreen.swift` | The open line's state, loading, timetable and its cache |
| `MapBuses.swift` | Driving the buses along their roads once a second |
| `Sheet.swift` | The bottom panel: header, home tabs, a stop's lines |
| `Cards.swift` | Stop, line, favourite and notice cards |
| `LineView.swift` | The line's Arrivals / Route / Timetable |
| `RailView.swift` | Metro and tram: lines on the map, a station's next trains |
| `StationExits.swift` | Station entrances, lifts, stop accessibility (ⓘ) |
| `SuburbanView.swift` | Proastiakos on the map (flag) |
| `TopBar.swift`, `SearchResults.swift` | Search bar, recent chips, search results |
| `SideMenu.swift` | The ☰ menu |
| `LineBrowser.swift` | Browse all lines; the notices sheet (list and calendar) |
| `TripView.swift`, `TripExtras.swift` | The trip planner, fares, sorting, recents |
| `TripMapView.swift` | A trip on the map, step by step |
| `TripFollow.swift` | Follow This Trip |
| `SavedTrips.swift` | Saved trips |
| `Watch.swift` | Bus alerts and their Live Activity |
| `LiveMap.swift` | The Live Activity's route map image |
| `AlertNotices.swift` | Notifications for new notices |
| `ArrivalCache.swift` | Last arrivals per stop, for offline |
| `CloudSync.swift` | iCloud sync of favourites and saved trips |
| `Links.swift` | `busmakro://` links, quick actions, sharing |
| `Intents.swift` | Siri, Shortcuts, Spotlight |
| `SettingsView.swift`, `WelcomeView.swift`, `WhatsNew.swift`, `Tips.swift` | Settings, welcome, What's New, tips |
| `Style.swift` | Sizes, colours, fonts, glass |
| `Accessibility.swift` | VoiceOver wording |
| `FeatureFlags.swift` | Feature flags |
| `DebugView.swift` | The Debug menu (Debug builds only) |
| `Diagnostics.swift` | MetricKit reports kept on the device |
| `el.lproj/` | Greek strings |
| `*.json` | Bundled data (see Data sources) |
