# App Review notes for 1.1

Paste into App Store Connect → 1.1 → App Review Information → Notes. Sign-in required: unticked.

---

BusMakro needs no account and has no paid or user-generated content. It shows live public transport in Athens, Greece (OASA buses and trolleys, STASY metro and tram) from OASA's public telematics API. It is an independent app, not affiliated with OASA or STASY.

Testing outside Athens: there are no stops near you. Tap the search bar and type "040" (a line) or "Syntagma" (a stop), or move the map to central Athens.

New in 1.1, and how to try it:
- Follow a bus / Live Activity: open a line (e.g. 040), and on the Arrivals tab tap the target button on an approaching bus. Its minutes and stops left appear on the Lock Screen and in the Dynamic Island.
- Wake me at my stop: on a line's Arrivals tab, tap the alarm clock button and choose a stop. The phone buzzes one stop before it and again on arrival.
- Share: the share button on a stop or line sends a link (tassosmak.github.io/b/...) that opens the app at that stop or line.
- Report a Problem: at the end of a stop's or line's list; it opens a pre-filled email in Mail. Nothing is sent by the app itself.
- Lock Screen widgets: long-press the Lock Screen → Customize → add a BusMakro widget.

Background location: used only while the user follows a bus, has a bus alert on, or has "wake me" on, so the app can keep checking the bus and notify in time. It stops when the bus arrives or the user cancels. The location never leaves the device during this.

Data sources: OASA Telematics API (public, no key), the open-source athens-transit-rt feed built from OASA data, STASY's public GTFS timetable, and Apple MapKit. No analytics, ads, tracking or AI services.
