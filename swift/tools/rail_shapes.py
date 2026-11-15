"""The real track of each metro and tram line, from OpenStreetMap (route relations), for the map.

STASY's timetable has stations but no track shapes, so the app drew straight lines between stations,
across buildings and parks. This writes RailShapes.json: {"T6": [[lat, lon], ...], ...}, one direction
of each line, its ways stitched end to end. Map data © OpenStreetMap contributors (ODbL).

    python3 tools/rail_shapes.py BusMakroApp/Shared/RailShapes.json
"""
import json
import sys
import urllib.parse
import urllib.request

SERVERS = ["https://maps.mail.ru/osm/tools/overpass/api/interpreter", "https://overpass-api.de/api/interpreter"]
LINES = {"M1": "subway", "M2": "subway", "M3": "subway", "T6": "tram", "T7": "tram"}
BBOX = "37.80,23.55,38.15,24.00"


def overpass(query):
    last = None
    for url in SERVERS:
        try:
            req = urllib.request.Request(url, data=urllib.parse.urlencode({"data": query}).encode(),
                                         headers={"User-Agent": "BusMakro rail shapes"})
            return json.load(urllib.request.urlopen(req, timeout=300))
        except Exception as e:  # try the next server
            last = e
    raise SystemExit(f"Overpass failed: {last}")


def ref_of(tags):
    """'M1', 'T6'… from the relation's ref ('1', 'Γ1', 'T6'…) and route type."""
    ref = (tags.get("ref") or "").strip().upper().replace("Τ", "T").replace("Μ", "M")
    if not ref:
        return None
    if tags.get("route") in ("tram", "light_rail"):
        return ref if ref.startswith("T") else "T" + ref
    return ref if ref.startswith("M") else "M" + ref


def stitch(ways):
    """Ways in relation order → one polyline, each way turned to continue from the last point."""
    line = []
    for w in ways:
        pts = [(p["lat"], p["lon"]) for p in w]
        if not pts:
            continue
        if not line:
            line = pts
            continue
        d = lambda a, b: (a[0] - b[0]) ** 2 + (a[1] - b[1]) ** 2
        end = line[-1]
        if d(end, pts[-1]) < d(end, pts[0]):
            pts.reverse()
        # the first way may itself be backwards: flip it if the second way joins its start
        if len(line) == len(ways[0]) and d(line[0], pts[0]) < d(end, pts[0]):
            line.reverse()
        line += pts[1:] if d(line[-1], pts[0]) < 1e-10 else pts
    return [[round(a, 6), round(b, 6)] for a, b in line]


def main():
    out_path = sys.argv[1] if len(sys.argv) > 1 else "RailShapes.json"
    data = overpass(f'[out:json][timeout:120];rel({BBOX})["type"="route"]["route"~"^(tram|subway|light_rail)$"];out geom;')
    shapes = {}
    for rel in data["elements"]:
        ref = ref_of(rel.get("tags", {}))
        if ref not in LINES or ref in shapes:  # one direction per line is enough to draw it
            continue
        ways = [m["geometry"] for m in rel.get("members", [])
                if m["type"] == "way" and m.get("role", "") in ("", "forward", "backward") and "geometry" in m]
        line = stitch(ways)
        if len(line) > 10:
            shapes[ref] = line
            print(ref, len(ways), "ways", len(line), "points")
    missing = sorted(set(LINES) - set(shapes))
    if missing:
        print("not found:", missing)
    with open(out_path, "w") as f:
        json.dump(shapes, f, separators=(",", ":"))


if __name__ == "__main__":
    main()
