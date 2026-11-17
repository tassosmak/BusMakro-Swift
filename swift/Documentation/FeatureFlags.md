# Feature flags

New behaviour goes behind a flag first, so it can be tried on a phone, turned off without deleting its
code, and shipped when ready. Flags live in `BusMakroApp/Shared/FeatureFlags.swift`.

## How they work

- `Flag` is an enum; each case has a `title`, a `note` (what it does), a `category` and `shipped`.
- `Flags.on(.someFlag)` is how code asks.
- **`shipped`** is what TestFlight and App Store builds get.
- **Debug builds** can override any flag in ☰ → Debug → Feature Flags. The override is kept on the
  device until reset. **Release builds ignore overrides**, so a flag left on in Debug never leaks out.
- Overrides can be passed at launch, which is how the UI tests run with the shipped flags:
  `-featureFlags '<dict><key>thessaloniki</key><true/></dict>'` (an empty `<dict/>` means "as shipped").
  Writing `defaults` while the app runs doesn't work: the app overwrites them.

## Adding a flag

1. Add a case to `Flag`.
2. Give it a `title`, a `note`, a `category`, and add it to the `shipped` list if it should be off.
3. Check `Flags.on(.yourFlag)` where the feature starts.
4. It shows in Debug → Feature Flags straight away.

## The flags

**Off in releases** (experiments and options still being decided):

| Flag | What it does |
|---|---|
| `thessaloniki` | Thessaloniki's buses, metro, notices and fares instead of Athens's (staseis-rt for Thessaloniki, OSETH). Takes effect at the next launch. |
| `citybus` | Another Greek city's buses from citybus.gr (pick the city in Debug → Map). Waiting on e-analysis's permission. |
| `suburban` | The Proastiakos (A1–A4) on the map, with Hellenic Train's trains live. |
| `feedGliding` | Buses drive on athens-transit-rt's own positions and pace, eased over when a new fix lands. |
| `missedRuns` | Today's timetable strikes out departures no bus ran. |
| `circularLines` | The Route tab split into the two halves of a loop line (824–826). |
| `railFrequencies` | Stations show "every ~N min" when STASY's timetable has run out. |
| `weekdayTabs` | The old timetable picker with all seven days. |
| `nativeTabBar` | Test: the folded panel gives way to iOS's own tab bar (iOS 26). |

**On in releases** (shipped features that can still be switched off):

| Area | Flags |
|---|---|
| Trip planner | `savedTrips`, `twoChangeTrips`, `tripMap`, `tripFilters`, `tripFares`, `tripSort`, `shareTrip`, `followTrip` |
| Notices | `serviceAlerts`, `noticeNotifications`, `swipeToHide`, `routeChanges` |
| Lines | `lastBus` |
| Stops and search | `stationExits`, `placeInfo`, `mapStopNames`, `shareStop`, `recents` |
| Look and app | `liquidGlass` (iOS 26), `tapHandleToExpand`, `tips`, `ratingPrompt`, `reportProblem` |

The authoritative list, with each flag's full note, is in `FeatureFlags.swift` and in the app under
Debug → Feature Flags.
