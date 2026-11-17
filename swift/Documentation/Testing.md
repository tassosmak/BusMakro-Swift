# Testing

Three layers: unit tests for the logic, a command-line check against live data, and Apple's
accessibility audit on the real screens.

## Unit tests (BusMakroKit)

```bash
cd swift/BusMakroKit && swift test
```

| Test file | Covers |
|---|---|
| `ApproachingTests` | Which buses approach a stop, stops away, estimated minutes (`LineMath`) |
| `FeedGlidingTests` | Easing a marker onto a new fix (`Movement.eased`, `offset`) |
| `OASAFormatTests` | Decoding OASA's string-typed JSON |
| `RunsTests` | Cancelled runs vs. gaps in the feed |
| `TripPlannerTests` | Walks, rides, changes, scoring |
| `STASYNoticesTests`, `OSETHNoticesTests` | Parsing the notice pages (titles, dates, de-duplication) |
| `SuburbanTests`, `ThessMetroTests` | Train decoding, Thessaloniki metro hours and frequency |

They need no network: fixtures are inline. Both XCTest and Swift Testing (`@Test`) are used.

## busmakro-check (live data)

```bash
cd swift/BusMakroKit && swift run busmakro-check            # stops near Syntagma, their lines and buses
swift run busmakro-check approach 814                         # buses heading to each stop of a line
swift run busmakro-check plan                                 # a sample trip
```

Useful when OASA or athens-transit-rt change their data: it shows at once whether decoding still works.

## Accessibility audit (UI tests)

`BusMakroApp/UITests/AccessibilityAudit.swift` runs Apple's `performAccessibilityAudit()` on the five
main screens: home, a stop (`busmakro://stop/60991`), a line (`line/040`), a station (`station/R115`)
and the trip planner (`plan`). **It must pass before a release.**

```bash
cd swift/BusMakroApp
xcodebuild -project BusMakro.xcodeproj -scheme BusMakro \
  -destination 'platform=iOS Simulator,name=iPhone 17 Pro' test -only-testing:BusMakroUITests
```

It needs the network (live data fills the screens). Each issue is printed as `AUDIT[screen] …`.

### How the audit runs the app

Launch arguments:

| Argument | Why |
|---|---|
| `-onboarded YES` | An existing user: no welcome screen. |
| `-noWhatsNew` | No What's New sheet covering the screens. |
| `-featureFlags <dict/>` | The flags as shipped, whatever the simulator's Debug overrides are. |
| `-auditSolid` | The glass drawn solid (as with Reduce Transparency), no animations, no 15-second refresh mid-measure. Contrast is then measured against the card, not the map showing through the glass, and never on a row mid-fade. |

### What it deliberately skips

Each with its reason in the test's comments:

- The map's own labels and annotations (MapKit draws them), and "potentially inaccessible text" with no
  element (MapKit's place names and road shields).
- A row cut in half by a list's edge: the hidden half was measured. Scrolled into view it's checked
  like any other row.
- "Dynamic Type partially unsupported" on text inside a scrolling list: the text does grow and wrap at
  the largest sizes (checked on screenshots at AX5); the audit counts the part that runs past the
  list's visible edge, which you scroll to.

Everything else (labels, contrast, hit targets, clipped text, Dynamic Type outside lists) must pass.

## By hand

- **Debug menu** (☰ → Debug, Debug builds only): feature flags, the stop-zoom slider, city picker,
  widget previews, `testActivity` (a Live Activity without a real bus), the welcome and What's New.
- `-testLiveActivity` at launch (DEBUG) starts a test Live Activity.
- Things only a phone can test: background location during bus alerts and Follow This Trip, Live
  Activity map redraws in the background, notifications through Focus, iCloud sync between two devices,
  the metro tunnel catch-up in Follow This Trip.
