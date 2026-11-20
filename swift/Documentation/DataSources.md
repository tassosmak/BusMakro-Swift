# Data sources

Everything BusMakro shows comes from public sources. None needs an account or an API key, except
citybus.gr's page token, which the app reads at run time (see below). Nothing about the user is sent.

## Athens

| Source | What | Code |
|---|---|---|
| **OASA telematics** `telematics.oasa.gr/api/` | Stops near a point, the lines at a stop, official arrival predictions, routes, timetables, schedule days | `OASAClient`, `Timetable`, `OASABackup` |
| **athens-transit-rt / staseis-rt** `transit.haroldpoi.dev` | Live bus positions with speed, delay, trip, the road ahead (`path`) and its pace; today's runs; Hellenic Train's trains | `TransitClient`, `Runs`, `Suburban` |
| **athens-transit-rt static data** `angelospk.github.io/staseis-rt/static/v1` (mirror: `transit.haroldpoi.dev/static/v1`) | Every line, its route variants and road shapes | `TransitClient`, `LineDetail`, `StopIndex` |
| **OASA announcements** (oasa.gr RSS, Greek and English) | Service notices and strikes | `Alerts` |
| **STASY GTFS** (data.gov.gr) | Metro and tram stations, lines and timetables, built into the app (`Rail.json`) | `Rail`, `tools/build_rail.py` |
| **STASY news page** (stasy.gr) | Metro and tram service notices (no feed; its WordPress API needs a login) | `STASYNotices` |
| **OpenStreetMap** (Overpass) | Tram tracks, station entrances and lifts, bus stop accessibility, Proastiakos tracks — bundled JSON | `tools/*.py`, `StationExits`, `RailShapes`, `Suburban` |
| **Apple Maps** (MapKit) | The map, place search, walking directions, Look Around | `ContentView`, `TripMapView` |

### Notes on OASA's API

- It answers only **POST**. Positional parameters go as `p1`, `p2`, … and every number comes back as a
  string.
- Predictions are per stop (`getStopArrivals`); a stop's lines come with their route codes.
- Timetables are per route variant and **kind of day** (Mon–Fri, Sat, Sun, and some lines' own days).
  Today's schedule (`getDailySchedule`) leaves out trips cancelled for the day, so it's preferred for
  today.

### athens-transit-rt

By [@angelospk](https://github.com/angelospk) (MIT), a Go port of
[athens-gtfs-realtime](https://github.com/foivospro/athens-gtfs-realtime) by
[@foivospro](https://github.com/foivospro). When it doesn't know a line (or is down), the app falls
back to OASA's own route and positions (`OASABackup`).

## Thessaloniki (experiment, flag `thessaloniki`)

| Source | What | Code |
|---|---|---|
| **OSETH's open GTFS** (data.gov.gr, dataset `42c9a7da-…`) | Lines, routes and shapes, stops, timetables: the newest release (about every two weeks) found through data.gov.gr's CKAN API, downloaded once (~9 MB) and built on the phone into a file per line; looked for again daily. A release whose dates have passed gives the timetable by the same weekday | `OSETHData` |
| **OSETH's live data** (`oseth.com.gr/{el\|en}/telematics-api`) | Live arrivals at a stop (each trip's minutes and bus) and each line's buses: what OSETH's passenger pages and the OSETH Bus app show. No key, but not a documented API: asked gently (a stop reused for 10 s, the route list for a day, a BusMakro User-Agent) | `OSETHLive` |
| **staseis-rt for Thessaloniki** | The fallback when OSETH's live data or its GTFS can't be had | `TransitClient`, `ThessClient` |
| **OSETH** (oseth.com.gr) | Service notices (announcement pages, Greek and English); fares from its FAQ | `OSETHNotices`, `TripFare.thessaloniki` |
| **OpenStreetMap** | Metro lines 1 and 2 (tracks and stations), entrances, lifts, stop accessibility | `tools/thess_metro.py`, `tools/station_exits.py --thessaloniki` |
| **THEMA announcements** | Metro hours and frequency (no timetable is published) | `ThessMetro` |

## Other Greek cities (experiment, flag `citybus`)

**citybus.gr** serves the urban buses of Patras, Heraklion, Larissa, Volos and others (27 cities,
`CityBus.places`): stops, lines, routes, live arrivals with bus positions, timetables (`CityBusClient`).

Its API isn't public. The app reads the same short-lived token the citybus.gr web page uses, **at run
time, from the city's page**; the token is never stored in the code. This stays a Debug-only experiment
until e-analysis (who runs citybus.gr) gives permission to use it in a release.

## Fares

| Fare | Amount | Source |
|---|---|---|
| 90-minute ticket (all modes, Athens) | €1.20 | OASA |
| Daily cap paying by bank card (Tap2Ride) | €4.10 (the 24-hour ticket) | OASA Tap2Ride FAQ |
| Airport express buses X93, X95, X96, X97 | €5.50 | OASA |
| Metro to or from the airport | €9.00 | OASA |
| Thessaloniki ticket (70 minutes, same mode) | €0.60 | OSETH FAQ |
| Thessaloniki X1, X2 (airport), 50 | €2.00 | OSETH FAQ |

Paying by contactless Visa or Mastercard (also Apple Pay / Google Pay / a watch) is always full fare;
each passenger needs their own card.

## Rebuilding bundled data

| File (in `BusMakroApp/Shared/`) | Rebuilt with |
|---|---|
| `Rail.json` | `tools/build_rail.py` from STASY's GTFS zip |
| `RailShapes.json` | `tools/rail_shapes.py` |
| `StationExits.json`, `StationLifts.json`, `StopAccess.json` | `tools/station_exits.py` |
| `Thess*.json` | `tools/station_exits.py --thessaloniki`, `tools/thess_metro.py` |
| `Suburban.json` | `tools/suburban_shapes.py` |
| `thessaloniki_stop_index.json`, `thessaloniki_line_routes.json` | from staseis-rt for Thessaloniki |

OpenStreetMap data is © OpenStreetMap contributors (ODbL); the app credits it where it's shown.
See [Tools](Tools.md) for how to run each script.
