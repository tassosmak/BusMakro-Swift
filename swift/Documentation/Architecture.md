 # Architecture

How BusMakro is put together: the two halves of the code, how state flows from the network to the
screen, and where to look when changing something.

- [The two halves](#the-two-halves)
- [The app at a glance](#the-app-at-a-glance)
- [State: Model, StopScreen and LineScreen](#state-model-stopscreen-and-linescreen)
- [Screens and navigation](#screens-and-navigation)
- [The map and moving buses](#the-map-and-moving-buses)
- [Refreshing and offline](#refreshing-and-offline)
- [Cities](#cities)
- [The trip planner](#the-trip-planner)
- [Alerts, Live Activities and widgets](#alerts-live-activities-and-widgets)
- [Notices](#notices)
- [Storage and iCloud](#storage-and-icloud)
- [Ways into the app](#ways-into-the-app)
- [Look and accessibility](#look-and-accessibility)
- [Conventions](#conventions)

## The two halves

```
swift/
├── BusMakroKit/        Swift package: data, no UI. Builds and tests with `swift` alone.
│   ├── Sources/BusMakroKit/     clients, models, timetables, trip planner, bus movement
│   ├── Sources/busmakro-check/  a command-line tool that exercises the package against live data
│   └── Tests/                   unit tests (XCTest and Swift Testing)
└── BusMakroApp/        The app (XcodeGen project): SwiftUI screens, map, widgets
    ├── Shared/         the app target (iPhone; the Mac build shares it)
    ├── Activity/       code shared by the app and the widget extension
    ├── Widgets/        the widget extension: Live Activities, Home Screen widget, Control Center
    └── UITests/        the accessibility audit
```

**BusMakroKit** knows nothing about SwiftUI or the screen. It fetches and decodes (OASA,
athens-transit-rt/staseis-rt, STASY, OSETH, citybus.gr), and holds the logic that is worth testing on
its own: which buses approach a stop and when (`LineMath`), where to draw a bus between GPS fixes
(`Movement`), timetables, the stop index, the trip planner, notice parsing. Everything public is
`Sendable`; clients are structs or actors.

**BusMakroApp** turns that into the app: the `Model` and its screen states, the map, the bottom panel,
the trip planner's screens, bus alerts, Live Activities, widgets, Siri and Shortcuts.

Keeping the split clean is what makes the planned Apple Watch app (and, one day, Android through the
Swift SDK for Android) possible: a new front end reuses BusMakroKit as it is.

## The app at a glance

```
BusMakroApp (App)
└── ContentView                      map + top bar + round buttons + panel
    ├── Map (MapKit)                 stops, buses, routes, metro/tram, trip
    ├── TopBar / RecentChips         search, ☰, ↻, recent stops
    ├── SearchResults                drops down under the search bar
    ├── PanelSlot → Sheet            the bottom glass panel, draggable
    │   └── PanelContent             home tabs | stop's lines | line (LineContent) | station (RailView)
    ├── SideMenu                     metro map, planner, saved trips, settings, debug
    └── sheets: TripView, SettingsView, NoticesSheet, LineBrowser, MetroMapView, DebugView,
                Onboarding (Welcome), WhatsNewView
```

`ContentView` owns the one `Model` (`@State private var model = Model()`) and passes it down. Views
read it directly; SwiftUI's Observation redraws only what read a changed property.

## State: Model, StopScreen and LineScreen

`Model` (`Shared/Model.swift`) is the app's state: an `@MainActor @Observable` class.

It holds what lives across screens:

| Area | Properties |
|---|---|
| Navigation | `screen` (`.home`, `.stop`, `.line`, `.station`), `homeTab`, the `show…` sheet flags |
| Home | `stops` (nearby), `favourites`, `recents`, `favLines` (arrivals at favourite stops) |
| Lines | `lines` (every line), `stopIndex` (every stop, for search and the planner) |
| You | `userLocation`, `home`, `work`, `nicknames`, `favouriteLines` |
| Trips | `savedTrips`, `recentTrips`, `followed` (a trip being followed) |
| Alerts | `alerts`, `hiddenAlerts`, `watches` (bus alerts) |
| Map buses | `drawn` (where each bus is drawn this second), `routes`, `holds`, `pinned` |
| Network | `online`, `serviceDown`, `lastUpdated`, `error` |

The state of the **open stop** and **open line** lives in two small objects of their own:

- **`StopScreen`** (`Shared/StopScreen.swift`): the stop's `lines` with their arrivals, `savedAt`
  (times from the cache while offline), the `buses` heading there, and its refresh `task`.
- **`LineScreen`** (`Shared/LineScreen.swift`): the route `detail`, live `vehicles`, OASA's
  `official` minutes, the selected `stop`, the `timetable` and its day, `runs`, `routeChange`, the
  selected `tab`, and its refresh `task`.

Opening a stop or a line **makes a new one**: `model.stopScreen = StopScreen()`,
`model.lineScreen = fresh`. Their `willSet` cancels the old refresh task, so nothing from the last
screen survives into the next one. (Before this split, a stop's buses stayed in memory while its line
was open and froze the line's buses on the map.)

A line's **timetable is cached** across screens: when a `LineScreen` is replaced, its timetable goes
into `model.timetableCache` (`LineScreen.Cached`), and opening that line again later the same day,
within 3 hours, shows it at once.

The functions that drive each screen are extensions of `Model` in the same files:

| File | Functions |
|---|---|
| `StopScreen.swift` | `open(_:)`, `loadStopLines`, `loadStopBuses`, `addSchedules` |
| `LineScreen.swift` | `openLine(_:at:)`, `refreshLine`, `take`, `loadTimetable`, `closeLine`, `approaching`, `variantID`, `spokenArrival` |
| `MapBuses.swift` | `renewRoutes`, `tickBuses` (the once-a-second bus movement) |
| `Watch.swift` | bus alerts: `watch`, `checkWatches`, `followChanged` |
| `TripFollow.swift` | Follow This Trip: `startFollowing`, `followTick`, `stopFollowing` |
| `TripView.swift`, `TripExtras.swift` | planning, fares, sorting |

## Screens and navigation

`model.screen` is the single source of truth for what the panel shows:

| `Screen` | Panel | Map |
|---|---|---|
| `.home` | Nearby / Favourites tabs | stops in view, favourite stops |
| `.stop(Stop)` | the stop's lines, soonest first | the stop, buses heading to it (labelled) |
| `.line(id, Stop?)` | Arrivals / Route / Timetable | the route, its stops, its live buses |
| `.station(id)` | next trains per line and direction | the station, its exits and lifts |

Every async load checks, when it returns, that the screen is still the one it was started for
(`guard case .line(id, _) = screen`), so a slow answer never lands on the wrong screen.

## The map and moving buses

Buses come with a GPS fix every few seconds to a minute. Between fixes the app drives each bus along
its road so the markers glide instead of jumping:

1. A new fix arrives (`LineScreen.take` or `loadStopBuses`) → `renewRoutes()` works out each bus's
   road ahead (`Movement.route`) and how far behind the drawn marker the fix landed (`holds`).
2. `tickBuses()` runs once a second: for each bus, `Movement.position` (or `Movement.eased` with the
   `feedGliding` flag) gives where it should be now; `drawn` is updated inside a 1-second linear
   animation, so the marker moves smoothly between the once-a-second points.
3. A bus you follow (`pinned`) snaps to your own location when you are on it.

Nothing is touched when no bus is on screen, so the map doesn't redraw every second for nothing.

## Refreshing and offline

- The open stop refreshes every **15 s** (`StopScreen.task`), the open line every **15 s**
  (`LineScreen.task`), bus alerts every **20 s** (`watchTask`), a followed trip every **8 s**.
- `NWPathMonitor` sets `online`; coming back online calls `retry()`, which reloads whatever is on screen.
- `serviceDown` is set when OASA or the live feed doesn't answer properly; the panel shows a banner.
- **Offline**: `ArrivalCache` keeps the last arrivals at the newest 60 stops; routes, stops, timetables,
  notices and nearby stops come from caches. A stop's saved times show at once on opening; the
  "Saved … ago" note only appears while offline or with the service down.

## Cities

`City` (BusMakroKit) is `athens` (the app), `thessaloniki` or `citybus` (experiments behind feature
flags). It's chosen once at launch in `BusMakroApp.init` and never changes while the app runs.

- `City.current.key(_:)` gives each city its own UserDefaults keys, so favourites, recents and saved
  trips don't mix.
- Clients branch on it: `TransitClient` (live feed and static data), `Model.stopLines` (OASA, staseis-rt
  for Thessaloniki, citybus.gr), `Alerts.fetch` (OASA + STASY, OSETH, none), `TripFare`.
- Bundled per-city data (`thessaloniki_stop_index.json`, `ThessRail.json`, `Thess*` accessibility
  files) is loaded in the background for non-Athens cities.

## The trip planner

`TripPlanner` (BusMakroKit) plans A → B with buses, trolleys, metro and tram:

1. Walk to stops within reach of the start (the stop index gives every stop and the lines through it).
2. Ride a line (its route variants give the order of stops) or a metro/tram line (STASY's stations).
3. Change at most twice (the second change only when one isn't enough), walk to the end.
4. Score by total time; the first wait is the real next arrival when known.

The app (`TripView`, `TripExtras`) adds filters (bus / metro / tram), sorting, fares (`TripFare`,
including the €4.10 daily cap for card payments), saved and recent trips, sharing, the trip map
(`TripMapView`) and Follow This Trip (`TripFollow`).

## Alerts, Live Activities and widgets

- **Bus alerts** (`Watch.swift`): "tell me when this bus is N stops away". A `BusWatch` per bus; the
  line is checked every 20 s; one notification, then the watch ends. Location stays on in the
  background while a watch is set.
- **Live Activity** (`Activity/BusActivity.swift`, `Widgets/BusMakroWidgets.swift`): the followed bus
  on the Lock Screen and in the Dynamic Island. The map on its right is a still image
  (`LiveMap.swift`, `MKMapSnapshotter`) saved in the App Group, because a Live Activity can't host a map.
- **Follow This Trip** (`TripFollow.swift`, `Activity/TripActivity.swift`): a second Live Activity
  that steps through a planned trip by location, and buzzes before each place to get off.
- **Home Screen widget** (`Widgets/NextBusesWidget.swift`, `Activity/WidgetFaces.swift`): next buses at
  favourite stops; favourites reach it through the App Group (`WidgetFavourites`).
- **Control Center** buttons (`Widgets/Controls.swift`, iOS 18+).

## Notices

`Alerts.fetch` (BusMakroKit) gathers service notices for the current city:

- **Athens**: OASA's RSS (Greek and English) plus STASY's news page (`STASYNotices`) for the metro and
  tram. Line numbers are read from the titles; notices with none are network-wide.
- **Thessaloniki**: OSETH's announcement pages (`OSETHNotices`).

The app shows them under ⚠, on affected lines and planned trips, in a list or a 14-day calendar
(`NoticesSheet`), and `AlertNotices` posts a notification for new ones about your lines or strikes
(at launch and through background refresh).

## Storage and iCloud

| What | Where |
|---|---|
| Favourites, recents, nicknames, Home/Work, saved trips, settings | `UserDefaults` (per city where it matters) |
| Arrivals cache, stop index, timetables, notices | caches in Application Support / Caches |
| Widget favourites, Live Activity map images | App Group `group.com.tassosmak.busmakro` |
| Your favourites on all your devices | iCloud key-value storage (`CloudSync.swift`) |

`CloudSync` keeps a copy of favourite stops and lines, nicknames, Home and Work, and saved trips in
`NSUbiquitousKeyValueStore`, each with a timestamp; the newer side wins, per key. When another device
changes something, `Model.reloadSaved()` reads it again.

## Ways into the app

`AppLink` (`Links.swift`) is every way in from outside: `busmakro://` links (`stop/ID`, `line/ID`,
`station/ID`, `plan`, `bus/…`), home screen quick actions, Siri and Shortcuts (`Intents.swift`),
Spotlight, the Live Activity and Control Center. `ContentView` hands the link to the model once it has
loaded.

## Look and accessibility

- `Style.swift` holds the sizes, radii, colours and the glass modifiers (`card()`, `glass()`,
  `panelGlass()`), and `Font.scaled(_:)`, which always maps to a text style so Dynamic Type works.
- Colours with contrast guarantees: `Color.subtle` (second lines), `quietText`, `strongBlue`,
  `liveText` (green), `laterText` (orange), `strikeText`, `badgeOrange`.
- With **Reduce Transparency** (or Increase Contrast) the glass becomes solid.
- `Speak` (`Accessibility.swift`) turns the screen's short forms into words for VoiceOver.
- `-auditSolid` (UI tests only) draws the glass solid, turns off animations and pauses refreshes, so
  the accessibility audit measures a still, solid screen. See [Testing](Testing.md).

## Conventions

- Comments say **why**, in plain English, and often name the bug they prevent.
- New behaviour goes behind a feature flag first (see [Feature flags](FeatureFlags.md)).
- After adding or removing files in `BusMakroApp`, run `xcodegen generate` (the project file is
  generated from `project.yml`).
- User-facing strings are English in code and translated in `Shared/el.lproj/Localizable.strings`.
