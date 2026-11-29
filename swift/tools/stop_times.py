"""OASA's planned time at every stop (its GTFS on the Open Data Hub) -> StopTimes.json, small.

For each route pattern ("line code|first stop|last stop"):
  s  each stop's place along the trip, in thousandths of the trip's time (0 at the start)
  d  the trip's length in minutes for each hour it can start (0-23), on a weekday, Saturday, Sunday
A stop's planned arrival = departure + s/1000 * d[kind][hour]. The 810's loop is 35 min late at
night and 50 at midday, and the share of it to each stop stays the same, so this keeps the
whole timetable's per-stop times in a few hundred kilobytes.

    python3 stop_times.py <gtfs folder or "hub"> StopTimes.json
"hub" downloads the newest feed from catalog.growthfund.gr (its big files come as .rar: needs bsdtar).
"""
import csv, json, os, statistics, subprocess, sys, tempfile, urllib.request
from collections import Counter, defaultdict

HUB = "https://catalog.growthfund.gr/api/3/action/package_show?id=dromologia-osy"
KINDS = {"wd": "day_3", "sa": "day_6", "su": "day_7"}  # a Wednesday for weekdays


def download(folder):
    with urllib.request.urlopen(HUB, timeout=60) as r:
        res = json.load(r)["result"]["resources"]
    for name in ["trips", "stop_times", "calendar"]:
        url = next(x["url"] for x in res if x["url"].rsplit("/", 1)[-1].split(".")[0] == name)
        to = os.path.join(folder, url.rsplit("/", 1)[-1])
        with urllib.request.urlopen(url, timeout=600) as r, open(to, "wb") as f:
            f.write(r.read())
        if to.endswith(".rar"):
            subprocess.run(["bsdtar", "-xf", to, "-C", folder], check=True)
            os.remove(to)


def secs(t):
    h, m, s = map(int, t.split(":"))
    return h * 3600 + m * 60 + s


def main(src, out):
    with tempfile.TemporaryDirectory() as tmp:
        if src == "hub":
            download(tmp)
            src = tmp
        build(src, out)


def build(src, out):
    kind_of = {v: k for k, v in KINDS.items()}
    trips = {t["trip_id"]: t for t in csv.DictReader(open(os.path.join(src, "trips.txt"), encoding="utf-8-sig"))
             if t["service_id"] in kind_of}
    valid = None
    cal = os.path.join(src, "calendar.txt")
    if os.path.exists(cal):
        rows = list(csv.DictReader(open(cal, encoding="utf-8-sig")))
        valid = [min(r["start_date"] for r in rows), max(r["end_date"] for r in rows)]

    shares = defaultdict(lambda: defaultdict(list))  # pattern -> stop -> [share]
    lengths = defaultdict(lambda: defaultdict(list))  # pattern -> (kind, hour) -> [minutes]
    count = Counter()

    def done(tid, rows):
        t = trips.get(tid)
        if not t or len(rows) < 2:
            return
        rows.sort()
        t0, t1 = rows[0][1], rows[-1][1]
        if t1 <= t0:
            return
        key = f"{t['route_id']}|{rows[0][2]}|{rows[-1][2]}"
        count[key] += 1
        lengths[key][(kind_of[t["service_id"]], (t0 // 3600) % 24)].append((t1 - t0) / 60)
        seen = set()
        for _, s, stop in rows:
            if stop in seen:  # a circular line's start again at the end: keep the first
                continue
            seen.add(stop)
            shares[key][stop].append((s - t0) / (t1 - t0))

    cur, rows = None, []
    with open(os.path.join(src, "stop_times.txt"), encoding="utf-8-sig") as f:
        for r in csv.DictReader(f):
            if r["trip_id"] != cur:
                if cur:
                    done(cur, rows)
                cur, rows = r["trip_id"], []
            if r["trip_id"] in trips:
                rows.append((int(r["stop_sequence"]), secs(r["departure_time"] or r["arrival_time"]), r["stop_id"]))
        if cur:
            done(cur, rows)

    patterns = {}
    for key in count:
        d = {}
        for kind in KINDS:
            hours = [statistics.median(lengths[key][(kind, h)]) if lengths[key][(kind, h)] else None for h in range(24)]
            if not any(v is not None for v in hours):
                continue
            # an hour with no trip starting: the nearest hour's length
            filled = [v if v is not None else next(hours[(h + o) % 24] for o in sorted(range(-12, 13), key=abs) if hours[(h + o) % 24] is not None)
                      for h, v in enumerate(hours)]
            d[kind] = [round(v) for v in filled]
        patterns[key] = {"s": {stop: round(statistics.median(v) * 1000) for stop, v in shares[key].items()}, "d": d}

    json.dump({"source": "OASA GTFS (Open Data Hub, CC BY 4.0)", "valid": valid, "p": patterns},
              open(out, "w"), ensure_ascii=False, separators=(",", ":"))
    print(len(patterns), "patterns,", sum(len(p["s"]) for p in patterns.values()), "stop times, valid", valid,
          "->", out, os.path.getsize(out) // 1024, "KB")


if __name__ == "__main__":
    main(*sys.argv[1:])
