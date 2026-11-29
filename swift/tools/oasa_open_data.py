"""OASA's open data (Open Data Hub, catalog.growthfund.gr, CC BY 4.0) -> BusMakroApp/Shared/OASAOpenData.json.

  kerb     stop codes with a raised kerb for wheelchairs (the bus ramp reaches the pavement)
  lifts    Line 1 (ISAP) station lifts, by Rail.json station id: [lat, lon, entrance, towards, info]
  tickets  ticket sale points: [lat, lon, address, kind]  (kind: kiosk/shop, OSY office, metro, tram)
  cards    where personal ATH.ENA cards are issued: [lat, lon, address, kind]
  taxi     taxi ranks near OASA stops: [lat, lon, name, area]

Run from swift/:  python3 tools/oasa_open_data.py   (OASA updates these every month or two)
"""
import csv, io, json, math, re, urllib.request, zipfile, xml.etree.ElementTree as ET

API = "https://catalog.growthfund.gr/api/3/action/package_show?id="
SETS = {"kerb": "prosbasimothta-amea", "tickets": "diktyo-polisis-eisithrion",
        "cards": "shmeia-ekdosis-karton-athinon", "taxi": "shmeia-me-tis-piatses-taxi",
        "lifts": "topothesies-anelkistiron-grammis-1"}
OUT = "BusMakroApp/Shared/OASAOpenData.json"


def get(url):
    with urllib.request.urlopen(url, timeout=60) as r:
        return r.read()


def latest(name):
    """The dataset's newest file (the catalog's resource list, newest upload first)."""
    res = json.loads(get(API + name))["result"]["resources"]
    res.sort(key=lambda x: x.get("last_modified") or x.get("created") or "", reverse=True)
    return get(res[0]["url"])


def kml(data):
    if data[:2] == b"PK":
        z = zipfile.ZipFile(io.BytesIO(data))
        data = z.read(next(n for n in z.namelist() if n.endswith(".kml")))
    root = ET.fromstring(data)
    strip = lambda t: t.split("}")[-1]
    for pm in root.iter():
        if strip(pm.tag) != "Placemark":
            continue
        f = {}
        for e in pm.iter():
            t = strip(e.tag)
            if t in ("name", "description", "coordinates"):
                f[t] = (e.text or "").strip()
            elif t == "Data":
                v = next((x.text for x in e if strip(x.tag) == "value"), None)
                f[e.get("name")] = (v or "").strip()
            elif t == "SimpleData":
                f[e.get("name")] = (e.text or "").strip()
        lon, lat = (float(x) for x in f.get("coordinates", "0,0").split(",")[:2])
        yield f, round(lat, 6), round(lon, 6)


def tidy(s):
    return re.sub(r"\s+", " ", s or "").strip()


def coord(s):
    """The lifts file writes 37.947.840 for 37.947840."""
    d = re.sub(r"\D", "", s)
    return round(float(d[:2] + "." + d[2:]), 6)


def dist(a, b, c, d):
    k = math.cos(math.radians(a))
    return math.hypot((a - c) * 111320, (b - d) * 111320 * k)


def main():
    out = {}
    out["kerb"] = sorted({f.get("stop_code") for f, _, _ in kml(latest(SETS["kerb"])) if f.get("stop_code")})
    out["tickets"] = [[la, lo, tidy(f.get("address") or f.get("name")), tidy(f.get("shmeio"))] for f, la, lo in kml(latest(SETS["tickets"]))]
    out["cards"] = [[la, lo, tidy(f.get("name")), tidy(f.get("shmeio"))] for f, la, lo in kml(latest(SETS["cards"]))]
    out["taxi"] = [[la, lo, tidy(f.get("name")), tidy(f.get("description"))] for f, la, lo in kml(latest(SETS["taxi"]))]

    stations = json.load(open("BusMakroApp/Shared/Rail.json"))["stations"]
    line1 = {k: v for k, v in stations.items() if "1" in v["lines"] or "M1" in v["lines"]} or stations
    lifts = {}
    rows = list(csv.reader(io.StringIO(latest(SETS["lifts"]).decode("utf-8-sig"))))[1:]
    for r in rows:
        if len(r) < 4 or not r[2].strip():
            continue
        la, lo = coord(r[2]), coord(r[3])
        sid, d = min(((k, dist(la, lo, v["lat"], v["lon"])) for k, v in line1.items()), key=lambda x: x[1])
        if d > 400:
            print("no station near lift", r[0], r[1], round(d))
            continue
        info = tidy(r[5] if len(r) > 5 else "")
        lifts.setdefault(sid, []).append([la, lo, tidy(r[1]), tidy(r[4]), "" if info == "-" else info])
    out["lifts"] = lifts

    json.dump(out, open(OUT, "w"), ensure_ascii=False, separators=(",", ":"))
    print({k: len(v) for k, v in out.items()}, "->", OUT)


if __name__ == "__main__":
    main()
