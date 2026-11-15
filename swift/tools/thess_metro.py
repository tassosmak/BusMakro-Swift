"""Thessaloniki's metro (lines 1 and 2) from OpenStreetMap, for the app's Thessaloniki mode: each
line's track and its stations in order. THEMA publishes no timetable data; the app shows its hours
and frequency. Map data © OpenStreetMap contributors (ODbL).

    python3 tools/thess_metro.py BusMakroApp/Shared/ThessMetro.json
"""
import sys

from suburban_shapes import build

LINES = {"M1": (6152448, "Ν.Σ.Σ. – Νέα Ελβετία", "New Railway Station – Nea Elvetia"),
         "M2": (7898294, "Ν.Σ.Σ. – Μίκρα", "New Railway Station – Mikra")}

if __name__ == "__main__":
    build(LINES, sys.argv[1] if len(sys.argv) > 1 else "ThessMetro.json")
