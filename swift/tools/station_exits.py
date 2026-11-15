#!/usr/bin/env python3
"""Accessibility data for the app, from OpenStreetMap:
  Shared/StationExits.json  metro and tram station entrances (step-free or not)
  Shared/StationLifts.json  lifts at each station
  Shared/StopAccess.json    bus stops by OASA stop number: wheelchair, shelter, bench, lighting, departures screen

    python3 tools/station_exits.py                                # fetches from Overpass
    python3 tools/station_exits.py ent.json lifts.json stops.json # or uses saved Overpass answers
    python3 tools/station_exits.py --thessaloniki                 # Thessaloniki: Thess*.json, by ThessRail.json

Each entrance goes to the nearest station in Rail.json within 350 m. Data © OpenStreetMap
contributors (ODbL): the station screen says so.
"""
import json, math, os, sys, urllib.parse, urllib.request

HERE = os.path.dirname(os.path.abspath(__file__))
SHARED = os.path.join(HERE, "..", "BusMakroApp", "Shared")
QUERY = """[out:json][timeout:80];(
node(37.85,23.55,38.15,24.0)[railway=subway_entrance];
node(37.85,23.55,38.15,24.0)[railway=train_station_entrance];
);out;"""
SERVERS = ["https://overpass-api.de/api/interpreter", "https://maps.mail.ru/osm/tools/overpass/api/interpreter"]


LIFTS = "[out:json][timeout:180];node(37.6,23.3,38.3,24.2)[highway=elevator];out;"
STOPS = "[out:json][timeout:270];node(37.6,23.3,38.3,24.2)[highway=bus_stop];out;"


def fetch(query=QUERY):
    for url in SERVERS:
        try:
            req = urllib.request.Request(url, data=urllib.parse.urlencode({"data": query}).encode(),
                                         headers={"User-Agent": "BusMakro station exits"})
            return json.load(urllib.request.urlopen(req, timeout=300))
        except Exception as e:
            print("failed:", url, e, file=sys.stderr)
    sys.exit("no Overpass server answered")


def dist(a, b, c, d):
    k = math.pi / 180
    x = (d - b) * k * math.cos((a + c) / 2 * k)
    return math.hypot(x, (c - a) * k) * 6_371_000


# --thessaloniki: the same for Thessaloniki (its metro from ThessRail.json, OASTH's stop numbers),
# written as ThessStationExits.json, ThessStationLifts.json and ThessStopAccess.json
THESS = "--thessaloniki" in sys.argv
if THESS:
    sys.argv.remove("--thessaloniki")
    QUERY = QUERY.replace("37.85,23.55,38.15,24.0", "40.50,22.80,40.75,23.10")
    LIFTS = LIFTS.replace("37.6,23.3,38.3,24.2", "40.50,22.80,40.75,23.10")
    STOPS = STOPS.replace("37.6,23.3,38.3,24.2", "40.45,22.70,40.80,23.20")
PREFIX = "Thess" if THESS else ""


def load(i, query):
    return json.load(open(sys.argv[i])) if len(sys.argv) > i else fetch(query)


def main():
    data = load(1, QUERY)
    stations = json.load(open(os.path.join(SHARED, PREFIX + "Rail.json" if THESS else "Rail.json")))["stations"]
    out = {}
    for e in data["elements"]:
        t = e.get("tags", {})
        best = min(stations.items(), key=lambda s: dist(e["lat"], e["lon"], s[1]["lat"], s[1]["lon"]))
        if dist(e["lat"], e["lon"], best[1]["lat"], best[1]["lon"]) > 350:
            continue
        out.setdefault(best[0], []).append({
            "name": t.get("name:el") or t.get("name") or "",
            "name_en": t.get("name:en") or t.get("int_name") or "",
            "lat": round(e["lat"], 6), "lon": round(e["lon"], 6),
            "step_free": t.get("wheelchair") == "yes",
        })
    for v in out.values():
        v.sort(key=lambda x: (not x["step_free"], x["name"]))
    path = os.path.join(SHARED, PREFIX + "StationExits.json")
    json.dump(out, open(path, "w"), ensure_ascii=False, separators=(",", ":"), sort_keys=True)
    print(f"{sum(map(len, out.values()))} entrances at {len(out)} of {len(stations)} stations → {path}")

    # lifts: the nearest station within 250 m
    lifts = {}
    for e in load(2, LIFTS)["elements"]:
        t = e.get("tags", {})
        best = min(stations.items(), key=lambda s: dist(e["lat"], e["lon"], s[1]["lat"], s[1]["lon"]))
        if dist(e["lat"], e["lon"], best[1]["lat"], best[1]["lon"]) > 250:
            continue
        lifts.setdefault(best[0], []).append({
            "name": t.get("name:el") or t.get("name") or t.get("description") or "",
            "name_en": t.get("name:en") or "",
            "lat": round(e["lat"], 6), "lon": round(e["lon"], 6),
            "level": t.get("level", ""),
        })
    path = os.path.join(SHARED, PREFIX + "StationLifts.json")
    json.dump(lifts, open(path, "w"), ensure_ascii=False, separators=(",", ":"), sort_keys=True)
    print(f"{sum(map(len, lifts.values()))} lifts at {len(lifts)} stations → {path}")

    # bus stops, by OASA's stop number (OSM's ref); only what's known, as short keys
    keys = {"wheelchair": "w", "shelter": "s", "bench": "b", "lit": "l", "passenger_information_display": "d",
            "tactile_paving": "t", "bin": "r"}
    # each by its number (OSM's ref is OASA's stop code), and by where it is, for the app to match
    # a stop whose number OSM doesn't have (or has an old one for) to the OSM stop within 20 m
    by_ref, by_pos = {}, []
    for e in load(3, STOPS)["elements"]:
        t = e.get("tags", {})
        info = {k: t[o] for o, k in keys.items() if t.get(o) in ("yes", "no", "limited")}
        if t.get("departures_board") in ("realtime", "yes") and "d" not in info:
            info["d"] = "yes"
        if not info:
            continue
        ref = (t.get("ref") or "").strip()
        if ref.isdigit():
            by_ref[ref.lstrip("0") or "0"] = info  # OASA's codes have no leading zero (030003 is 30003)
        by_pos.append([round(e["lat"], 5), round(e["lon"], 5), info])
    path = os.path.join(SHARED, PREFIX + "StopAccess.json")
    json.dump({"ref": by_ref, "pos": by_pos}, open(path, "w"), separators=(",", ":"), sort_keys=True)
    print(f"{len(by_ref)} stops by number, {len(by_pos)} by place → {path}")


if __name__ == "__main__":
    main()
