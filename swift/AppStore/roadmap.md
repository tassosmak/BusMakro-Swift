# BusMakro roadmap

1.0 is live on the App Store (November 2026). This is what each next version brings.

---

## 1.1: fixes and live trips (submit ~10–12 November)

**Status:** TestFlight build 3. The fixes made since then need to be moved in before submitting.

### New
- **Live Activity:** follow a bus and see its countdown on the Lock Screen and in the Dynamic Island
- **Wake me at my stop:** a ⏰ button on each bus card. It buzzes one stop before yours and again at your stop, and it gets through Focus.
- **Lock Screen widgets:** your stop's next buses
- **Share a bus:** a link that opens the app on that line, at that stop, following that bus (with a web page for friends without the app)
- **Trip planner:** leave now or at a time you choose
- **Take Me To…:** one menu for Home and Work
- **First-time tips** for the bell and Follow buttons
- **Rating prompt** after 3 days of use, never during an alert

### Fixes
- Arrivals and timetables came back empty after OASA changed its data format
- Buses glide again on the map when the live feed is missing
- Each bus shows once (it was duplicated for every route)
- Buses no longer run ahead on the map and jump back
- Wake me:
  - buzzes even if the bus passed your stop between two readings;
  - works for a bus that turns round at the end of the line;
  - a watch that never reaches your stop ends after 30 minutes
- No double alerts, and no Live Activities left on the Lock Screen
- Alerts and Live Activities use the app's language
- The version number reads 1.1 (it said 1.0)
- Route names and schedules are no longer cut off; the panel and cards have better contrast

### To move in from the 1.2 work (fixes)
- The full-size panel no longer hides the last stops
- Smoother panel drag (less lag)
- Dragging the panel no longer opens "Browse a line…" by mistake
- A timetable row no longer disappears while scrolling

### Before submitting
- [ ] Build 3 passes beta review and testers try it for a few days
- [ ] Push the privacy policy to GitHub (background location)
- [ ] App Store "What's New" text in English and Greek

---

## 1.2: your daily commute (TestFlight late November, App Store early–mid December)

**Status:** built and on the developer's phone; not committed or in TestFlight yet.

### New
- **Service alerts:**
  - a ⚠ button beside "Browse a line…" opens OASA's notices;
  - affected lines show a ⚠;
  - planned trips show notices about their buses;
  - notifications for new notices on your lines and for strikes;
  - swipe a notice away if it doesn't affect you (it can be shown again from Settings)
- **Offline:** routes, stops, timetables, alerts and nearby stops work with no signal (live times need a connection)
- **Saved trips:** ★ a trip in the planner, then plan it in one tap from the planner or the side menu
- **Siri and Shortcuts:**
  - "When should I leave for [trip]?";
  - "Any problems on the [line]?";
  - an Open Saved Trip action
- **Control Center buttons** (iOS 18): Next Buses, Take Me Home, Plan a Trip. They also work on the Lock Screen and the Action button.
- **Redesigned Home Screen widgets:**
  - clear background;
  - big countdowns, destinations and "then N min";
  - layouts for small, medium and large;
  - readable in clear and tinted styles
- **Lines browser:** search, your lines, and all lines by type (trolleys, express, airport, night, buses), instead of one long menu of about 300 lines
- **Circular lines** (162 of them, like 824–826):
  - the Route tab splits into the two directions;
  - the timetable adds estimated times from where the bus turns round
- **Trip planner:**
  - trips with two changes when one isn't enough;
  - tells you when it can't find your location (it used to spin forever)
- **Panel:** tap the handle to open it full size

### Polish
- Haptics: the panel snapping into place, swipe-to-hide, saving a trip, picking a line
- Animated notice and star buttons; smooth sheet and list transitions (Reduce Motion respected)
- A lighter, glassier panel

### Before submitting
- [ ] Commit, then set the version to 1.2
- [ ] Test on the phone: notifications, offline (airplane mode), Siri, Control Center
- [ ] Privacy policy: background checks for service notices
- [ ] New App Store screenshots and promo video with the 1.1 and 1.2 features

---

## 1.3: routine and reach (early 2027, plan)

### Planned
- **Commute reminders:** "Your 040 leaves in 5 min", every weekday at a time you choose
- **Saved-trip widget:** "Leave in 6 min for the 040" on the Home Screen
- **Metro and tram widget:** next trains at a station
- **Apple Watch app:** next buses, and wake me as a tap on your wrist
- **Liquid Glass design:** finish the `glass` branch
- **Battery:** low-accuracy location while a plain Notify Me alert is on

### Money
- **BusMakro Plus**, a lifetime unlock or small yearly price: commute reminders, the Watch app, extra widgets, alternate icons. The core app stays free.
- **Tip jar** in Settings

---

## 1.4: getting around Athens (spring 2027, plan)

### Planned
- **Tourist mode:**
  - the airport, Piraeus port, Rafina and Lavrio ports, and the main sights (Acropolis, Syntagma, Plaka, Monastiraki) as one-tap destinations;
  - English-first wording;
  - tips on fares and tickets
- **Fares and tickets:** what a trip costs (90-minute ticket, airport ticket, daily and 5-day passes) and where to buy or top up an Athena Card
- **Accessibility info:** which stations have lifts, step-free routes in the trip planner, and the low-floor buses OASA marks
- **Walking directions** to the first stop and from the last, drawn on the map
- **Bike and scooter legs**, if a public feed for them is available
- **Trip planner:** "arrive by" a time, as well as "leave at"

### Quality
- Finish the accessibility audit (contrast, Dynamic Type, VoiceOver on the map)
- Tests for wake me, alerts, offline and two-change trips

---

## 1.5: bigger screens and more cities (summer 2027, plan)

### Planned
- **iPad layout:** the map with a side panel, Split View, keyboard shortcuts
- **Mac:** a proper Mac version of the same app (it already builds for macOS)
- **Thessaloniki (OASTH):**
  - a city switch;
  - live buses if OASTH grants API access, timetables and routes otherwise;
  - the Thessaloniki metro
- **CarPlay:** the next buses at your saved stops, and wake me on the car screen (for taxi and car commuters who switch to the bus or metro)
- **Crowding hints:** how full buses usually are at that time, learned from OASA's arrival data

### Growth
- **Sharing:**
  - a weekly "your commute" summary (time spent, buses caught);
  - share a trip with friends, not just a bus
- **Feedback in the app:** report a wrong time or stop, which helps fix data quickly
- **Localisation:** wording checked by native speakers; maybe more languages for tourists (French, German, Italian)

---

## Maybe later
- Live train positions for the metro, if STASY publishes them
- Ferry and suburban railway (Proastiakos) times
- A web version for desktops

