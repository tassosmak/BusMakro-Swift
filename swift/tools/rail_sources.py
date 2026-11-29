"""The newest metro/tram timetable from every place STASY's GTFS feed is published, as rail.json.

STASY's feed on data.gov.gr stopped at July-August 2026, while the Open Data Hub
(catalog.growthfund.gr) had the same feed for September-October: each source is built with
build_rail.py and the one running latest is kept. A source that fails is skipped. A build whose
stations differ from the current file's (their ids are what lifts and exits are filed under) is
refused, so a changed feed can't quietly put the wrong lifts on a station.

    python3 rail_sources.py docs/rail.json
"""
import json, os, subprocess, sys, tempfile, urllib.request

HERE = os.path.dirname(os.path.abspath(__file__))
DATA_GOV = "https://data.gov.gr/dataset/4e897a75-975a-4ce7-af65-f32ea01f93b9/resource/5e3858ee-d9ba-48c2-9015-744ea160976d/download/stasy_gtfs.zip"
HUB = "https://catalog.growthfund.gr/api/3/action/package_show?id=dromologia-statheron-sygkinonion"
FILES = ["agency.txt", "routes.txt", "stops.txt", "trips.txt", "stop_times.txt", "calendar_dates.txt"]


def get(url, to):
    with urllib.request.urlopen(url, timeout=300) as r, open(to, "wb") as f:
        f.write(r.read())


def data_gov(tmp):
    path = os.path.join(tmp, "stasy_gtfs.zip")
    get(DATA_GOV, path)
    return path


def hub(tmp):
    folder = os.path.join(tmp, "hub")
    os.makedirs(folder)
    with urllib.request.urlopen(HUB, timeout=60) as r:
        res = json.load(r)["result"]["resources"]
    for name in FILES:
        url = next(x["url"] for x in res if x["url"].rsplit("/", 1)[-1] == name)
        get(url, os.path.join(folder, name))
    return folder


def stations(data):
    return {k: v["name"] for k, v in data["stations"].items()}


def main(out):
    current = json.load(open(out)) if os.path.exists(out) else None
    best = None
    with tempfile.TemporaryDirectory() as tmp:
        for name, fetch in [("data.gov.gr", data_gov), ("Open Data Hub", hub)]:
            try:
                src = fetch(tmp)
                built = os.path.join(tmp, name.replace(" ", "") + ".json")
                subprocess.run([sys.executable, os.path.join(HERE, "build_rail.py"), src, built], check=True)
                data = json.load(open(built))
            except Exception as e:  # one source down shouldn't stop the other
                print(f"{name}: skipped ({e})")
                continue
            print(f"{name}: valid {data['valid']}")
            if current and stations(data) != stations(current):
                print(f"{name}: refused, its stations differ from the current file's")
                continue
            if best is None or data["valid"][1] > best["valid"][1]:
                best = data
    if best is None:
        sys.exit("no source could be built")
    if current and best["valid"][1] <= current["valid"][1]:
        print("nothing newer than", current["valid"])
        return
    json.dump(best, open(out, "w"), ensure_ascii=False, separators=(",", ":"))
    print("wrote", out, best["valid"])


if __name__ == "__main__":
    main(sys.argv[1])
