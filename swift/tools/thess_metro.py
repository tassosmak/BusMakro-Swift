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


def as_rail(metro_path, out_path):
    """The same lines in the app's Rail format (as Athens's Rail.json), so stations look and open the
    same: stations with ids and lines, each line both ways. No departures (THEMA publishes no
    timetable): `headways` says about how often trains pass each station instead."""
    import json
    lines = json.load(open(metro_path))["lines"]
    colors = {"M1": "#D62B30", "M2": "#1A73CC"}
    ids, stations, out_lines = {}, {}, []
    for l in lines:
        for s in l["stations"]:
            if s["name"] not in ids:
                ids[s["name"]] = f"TH{len(ids) + 1:02d}"
                stations[ids[s["name"]]] = {"name": s["name"], "name_en": s["name_en"], "lat": s["lat"], "lon": s["lon"], "lines": []}
            stations[ids[s["name"]]]["lines"].append(l["id"])
        seq = [ids[s["name"]] for s in l["stations"]]
        out_lines.append({"id": l["id"], "name": l["name"], "name_en": l["name_en"], "kind": "metro", "color": colors[l["id"]],
                          "dirs": [{"d": "0", "to": l["stations"][-1]["name"], "stations": seq},
                                   {"d": "1", "to": l["stations"][0]["name"], "stations": seq[::-1]}]})
    # minutes between trains at a station, whichever line: about 3 where both lines run, about 4½ on
    # the Kalamaria branch (THEMA, Aug 2026); none announced for the Nea Elvetia branch, so none given
    headways = {sid: (3 if len(st["lines"]) > 1 else 4.5) for sid, st in stations.items()
                if len(st["lines"]) > 1 or st["lines"] == ["M2"]}
    json.dump({"lines": out_lines, "stations": stations, "departures": {}, "headways": headways},
              open(out_path, "w"), ensure_ascii=False, separators=(",", ":"))
    print(len(stations), "stations,", len(out_lines), "lines →", out_path)
