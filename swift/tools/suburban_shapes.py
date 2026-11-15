"""Athens's suburban railway (Proastiakos A1-A4) from OpenStreetMap, for the map: each line's track
and its stations in order. Hellenic Train publishes no open data; the live trains come from
athens-transit-rt. Map data © OpenStreetMap contributors (ODbL).

    python3 tools/suburban_shapes.py BusMakroApp/Shared/Suburban.json
"""
import json
import subprocess
import sys

from rail_shapes import stitch

SERVERS = ["https://overpass-api.de/api/interpreter", "https://maps.mail.ru/osm/tools/overpass/api/interpreter"]
# one direction of each line (OSM relation ids), as the line is usually named
LINES = {"A1": (8467445, "Πειραιάς – Αεροδρόμιο", "Piraeus – Airport"),
         "A2": (8467443, "Άνω Λιόσια – Αεροδρόμιο", "Ano Liosia – Airport"),
         "A3": (8467442, "Αθήνα – Χαλκίδα", "Athens – Chalkida"),
         "A4": (8467515, "Πειραιάς – Κιάτο", "Piraeus – Kiato")}


def overpass(query):
    for url in SERVERS:  # curl: Python's SSL here fails some servers' handshakes
        out = subprocess.run(["curl", "-s", "-m", "300", "-A", "BusMakro rail shapes", "--data-urlencode",
                              f"data={query}", url], capture_output=True, text=True).stdout
        try:
            return json.loads(out)
        except ValueError:
            continue
    raise SystemExit("Overpass failed")


def main():
    out_path = sys.argv[1] if len(sys.argv) > 1 else "Suburban.json"
    build(LINES, out_path)


def build(LINES, out_path):
    """Each line (ref → (OSM relation id, Greek name, English name)) with its track and stations, to out_path."""
    ids = ",".join(str(v[0]) for v in LINES.values())
    data = overpass(f"[out:json][timeout:200];rel(id:{ids});out geom;rel(id:{ids});node(r);out;")
    nodes = {e["id"]: e for e in data["elements"] if e["type"] == "node"}
    rels = {e["id"]: e for e in data["elements"] if e["type"] == "relation"}
    lines = []
    for ref, (rid, name, name_en) in LINES.items():
        rel = rels[rid]
        ways = [m["geometry"] for m in rel["members"] if m["type"] == "way" and m.get("role", "") == "" and "geometry" in m]
        stations = []
        for m in rel["members"]:
            if m["type"] == "node" and m.get("role", "").startswith("stop") and m["ref"] in nodes:
                n = nodes[m["ref"]]
                t = n.get("tags", {})
                nm = t.get("name") or t.get("name:el")
                if nm and (not stations or stations[-1]["name"] != nm):
                    stations.append({"name": nm, "name_en": t.get("name:en", ""), "lat": round(n["lat"], 6), "lon": round(n["lon"], 6)})
        shape = stitch(ways)
        lines.append({"id": ref, "name": name, "name_en": name_en, "shape": shape, "stations": stations})
        print(ref, len(ways), "ways", len(shape), "points", len(stations), "stations")
    with open(out_path, "w") as f:
        json.dump({"lines": lines}, f, ensure_ascii=False, separators=(",", ":"))


if __name__ == "__main__":
    main()
