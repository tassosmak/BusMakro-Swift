# BusMakro roadmap

1.0 is live on the App Store (November 2026). 1.1 was submitted on 11 November 2026 and is waiting for review. This is what each next version brings.

---

## 1.1: fixes and live trips (in review)

**Status:** build 1.1 (5) submitted to App Review on 11 November 2026, released manually once approved. Screenshots, description, What's New and review notes are in this folder; the privacy policy (background location while following a bus) is live.

### New
- **Live Activity:** follow a bus and see its countdown on the Lock Screen and in the Dynamic Island
- **Wake me at my stop:** a buzz one stop before yours and again at your stop, through Focus
- **Lock Screen widgets** with your stop's next buses
- **Share a bus or a stop:** a link that opens the app there (a web page for friends without it)
- **Trip planner:** leave now or at a time you choose; Take Me To… Home or Work
- **Circular lines:** pick a direction on the Route tab
- **"Last bus today"**, live times green and timetable times orange, **Report a Problem**
- First-time tips; a rating prompt after 3 days of use

### Fixes
- Today's timetable follows OASA's schedule for the day (cancelled trips no longer show)
- Arrivals and timetables work again after OASA changed its data
- Buses glide on the map, no longer run ahead and jump back, and show once
- Wake me works when a bus turns round at the end of the line; no double alerts or leftover Live Activities
- The version reads 1.1; names and times are no longer cut off; better contrast

---

## 1.2: your daily commute (TestFlight next, App Store December)

**Status:** done and committed on `swiftui`; not in TestFlight yet.

### New
- **Trip map:** the trip step by step on a map, with walking directions, which side of the street the stop is on, a colour per mode, satellite view and Look Around
- **Follow This Trip:** a Live Activity that steps through the trip and buzzes before each change; it catches up after the metro (no GPS underground)
- **Trip planner:** Bus / Metro / Tram filters, sorting (fastest, fewest changes, least walking), fares (90-minute ticket, airport fares), recent trips, saved trips, share a trip, trips with two changes
- **Recent searches** at home
- **Stations and stops:** entrances and lifts on the map (OpenStreetMap) and an ⓘ sheet with the stop number and accessibility details
- **Service notices:** OASA's notices, ⚠ on affected lines and planned trips, notifications for your lines and strikes, swipe away what doesn't affect you
- **Temporary routes:** stops not served today and temporary stops
- **Lines browser:** search, your lines, all lines by type
- **Offline:** routes, stops, timetables, notices and nearby stops without signal
- **Siri and Shortcuts**, **Control Center buttons** (iOS 18), **redesigned widgets**
- **Exact metro times** again, with a note while STASY's timetable is old

### Fixes and polish
- Two bug hunts (about 18 fixes), among them: a line opened offline stuck as "not running"; wake me turning off background location during a followed trip; links opening before the line list loaded; fares counted from the front door
- Accessibility: green and orange times darker in light mode (4.1–4.6:1, was about 2:1)
- Haptics, animated buttons, smoother panel; opening a stop animates; a larger ☰ button

### Before submitting
- [ ] Set the version to 1.2, build 1.2 (6) for TestFlight (Liquid Glass and Thessaloniki stay off)
- [ ] What's New in English and Greek
- [ ] Privacy policy: Follow This Trip's background location; background checks for new notices
- [ ] App Store screenshots with the trip map, Follow This Trip, ⓘ and notices
- [ ] A metro ride to check Follow This Trip catching up after the tunnel

---

## 1.3: Liquid Glass (early 2027, plan)

### Headline
- **Liquid Glass design** (built, behind its flag): glass panel, rows (bright top rim in light mode, a faint sheen in dark), glass line badges (yellow for trolleys), glass stop pins and buses, the map buttons and search bar blending together, rolling minutes
  - [ ] Rows scrolled past the panel's bottom show outside it on iOS 27 (test with Xcode 27)
  - [ ] Check the frame where the panel shrinks
  - [ ] A last look in light and dark mode, with Reduce Transparency and Increase Contrast

### Candidates
- **Loading placeholders:** shimmering row outlines while times load, instead of an empty panel
- **Commute reminders:** "Your 040 leaves in 5 min", on the days and times you choose
- **"Arrive by"** in the trip planner
- **Saved-trip widget** and a **metro / tram widget**
- **Countdown underground** for Follow This Trip (on hold)

### Money (maybe)
- **BusMakro Plus** (reminders, Watch app, extra widgets, icons) or a **tip jar**; the core app stays free

---

## Later

- **Apple Watch app:** next buses, and wake me as a tap on your wrist
- **iPad and Mac layouts**
- **Thessaloniki:** works as a hidden Debug experiment (staseis-rt), not planned as a feature yet
- **Crowding hints** and **delay history** from OASA's arrival data
- **VoiceOver rotors** (jump between stops on a route, between live buses)
- **Android:** shelved for now. Plan when picked up: BusMakroKit compiled with the Swift Android SDK (shared logic), screens rebuilt in Jetpack Compose, Google Maps or MapLibre, ongoing notifications for Live Activities, Glance widgets; about 2–3 months for the 1.1 features. Needs an Android phone for background location and notifications

## Parked

- **Proastiakos:** no open data, and Hellenic Train's timetable search is behind bot protection. Possible only if they publish GTFS (or answer a request for it)
- **Private code repo:** first move the website (`docs/`) to the tassosmak.github.io repo, keeping the same URLs
- **Proper-case stop names:** people know OASA's names as written on the signs
