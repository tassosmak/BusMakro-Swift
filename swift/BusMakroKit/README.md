# BusMakroKit

BusMakro's data layer: a Swift package with no UI. It fetches, decodes and reasons about Athens's
(and, as experiments, Thessaloniki's and other Greek cities') public transport, and is shared by the
iPhone/Mac app and its widgets. It builds and tests with the command-line tools alone.

```bash
swift build
swift test
swift run busmakro-check            # live: stops near Syntagma, their lines and buses
```

Platforms: iOS 17, macOS 14 (see `Package.swift`). Everything public is `Sendable`.

## What's inside

### Clients

| File | Type | What |
|---|---|---|
| `OASAClient.swift` | `OASAClient` | OASA's telematics API: stops near a point, lines at a stop, predictions, routes, schedule days, timetables. POST only; numbers come back as strings. |
| `TransitClient.swift` | `TransitClient` | athens-transit-rt / staseis-rt: live buses, lines and route variants (static data), today's runs, trains. Follows `City.current`. |
| `OASABackup.swift` | `OASABackup` (actor) | Lines whose route and buses come from OASA when athens-transit-rt doesn't know them or is down. |
| `CityBus.swift` | `CityBusClient` (actor), `CityBus` | citybus.gr (Patras, Heraklion, Larissa…): experiment. |
| `City.swift` | `City`, `ThessClient` | Which city the app shows; per-city keys and folders; Thessaloniki's arrivals and timetables. |

### Models

| File | Types |
|---|---|
| `Models.swift` | `Stop`, `StopLine` (a line at a stop with its arrivals), `Vehicle` (a live bus), `LineSummary`, `Scheduled` |
| `Line.swift` | `LineDetail` (variants and stops), `LineMath` (which buses approach a stop, stops away, minutes), `Approaching` |
| `Timetable.swift` | `Timetable` (a variant's departures each way), OASA schedule days |
| `Rail.swift` | `Rail`: metro and tram stations, lines, timetables (from `Rail.json`), headways |
| `Suburban.swift` | `SuburbanTrain`: Hellenic Train's trains on the move |
| `ThessMetro.swift` | Thessaloniki's metro hours and frequency |
| `Runs.swift` | `LineRuns`: today's departures and whether a bus ran them |
| `RouteChange.swift` | `RouteChange`: a line's route today against its usual one (diversions) |

### Logic

| File | What |
|---|---|
| `Movement.swift` | Where to draw a bus between GPS fixes: along its road, at its pace, for at most 90 s; holding or easing when a new fix lands; `nextStop`, `slice` |
| `TripPlanner.swift` | A → B with walks, buses, trolleys, metro and tram, up to two changes |
| `StopIndex.swift` | Every stop of every line for search (OASA has none); cached for a day |
| `History.swift` | What the app learns from watching OASA's predictions (on the device) |
| `Translit.swift` | Greek → Latin (ELOT 743) and search normalisation |
| `Geo.swift` | Distances (haversine) |

### Notices

| File | What |
|---|---|
| `Alerts.swift` | `ServiceAlert` and `Alerts.fetch`: OASA's RSS (+ STASY in Athens, OSETH in Thessaloniki), line numbers from titles, dates, saved copy for offline |
| `STASYNotices.swift` | Metro and tram notices from STASY's news page |
| `OSETHNotices.swift` | Thessaloniki's notices from OSETH's announcement pages |

## busmakro-check

`Sources/busmakro-check/main.swift` is a small command-line tool that runs the package against live
data: `approach <line>` lists the buses heading to each stop of a line, `plan` runs a sample trip.

## Tests

`Tests/BusMakroKitTests/`: see [Testing](../Documentation/Testing.md). Fixtures are inline; no network.

## More

- [Architecture](../Documentation/Architecture.md) — how the app uses this package
- [Data sources](../Documentation/DataSources.md) — every API and file, with notes on their quirks
