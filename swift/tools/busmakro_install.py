#!/usr/bin/env python3
"""busmakro-install: see your BusMakro builds and put one on your iPhone.

  busmakro-install                  menu: pick a build, pick a device, install
  busmakro-install list             every build it can install
  busmakro-install build [debug|release] [--branch main|release/1.0]
                                    build a fresh one (kept in swift/builds/)
  busmakro-install install [N]      install build N from the list (newest = 1)
  busmakro-install devices          connected iPhones

Builds are development-signed (team LXL43GG782), so they install straight over
USB or Wi-Fi. App Store / TestFlight archives can't be installed this way:
Apple only lets the TestFlight app install those.
"""
import argparse, glob, json, os, plistlib, subprocess, sys, tempfile, time
from datetime import datetime
from pathlib import Path

REPO = Path(os.environ.get("BUSMAKRO_REPO", Path(__file__).resolve().parents[2]))
APP_DIR = REPO / "swift" / "BusMakroApp"
BUILDS = REPO / "swift" / "builds"
DERIVED = Path.home() / "Library/Developer/Xcode/DerivedData"
TEAM = "LXL43GG782"
BUNDLE = "com.tassosmak.busmakro"


def run(cmd, **kw):
    return subprocess.run(cmd, text=True, **kw)


# ---------- builds ----------

def app_info(app: Path):
    try:
        with open(app / "Info.plist", "rb") as f:
            p = plistlib.load(f)
    except Exception:
        return None
    if p.get("CFBundleIdentifier") != BUNDLE:
        return None
    if "iPhoneOS" not in p.get("CFBundleSupportedPlatforms", []):
        return None  # simulator or Mac build: can't go on a phone
    config = "Debug" if "Debug" in str(app) or "debug" in app.parent.name else "Release"
    return {
        "path": app,
        "version": p.get("CFBundleShortVersionString", "?"),
        "build": p.get("CFBundleVersion", "?"),
        "config": config,
        "date": datetime.fromtimestamp(app.stat().st_mtime),
        "where": "saved" if BUILDS in app.parents else "Xcode",
    }


def find_builds():
    paths = glob.glob(str(BUILDS / "*" / "BusMakro.app"))
    paths += glob.glob(str(DERIVED / "BusMakro-*" / "Build/Products/*-iphoneos/BusMakro.app"))
    found = [i for i in map(lambda p: app_info(Path(p)), paths) if i]
    return sorted(found, key=lambda b: b["date"], reverse=True)


def show_builds(builds):
    if not builds:
        print("No phone builds yet. Make one:  busmakro-install build")
        return
    print(f"{'#':>3}  {'version':<10}{'type':<9}{'built':<18}{'from':<7}")
    for n, b in enumerate(builds, 1):
        print(f"{n:>3}  {b['version'] + ' (' + b['build'] + ')':<10}{b['config']:<9}"
              f"{b['date']:%d %b %H:%M}{'':<6}{b['where']:<7}")


def build(config="debug", branch=None):
    config = config.capitalize()
    src = APP_DIR
    tmp = None
    if branch:  # build another branch without touching your checkout
        tmp = tempfile.mkdtemp(prefix="busmakro-")
        if run(["git", "-C", str(REPO), "worktree", "add", "--detach", tmp, branch]).returncode:
            sys.exit(f"Couldn't check out {branch}")
        src = Path(tmp) / "swift" / "BusMakroApp"
    try:
        if run(["xcodegen"], cwd=src, stdout=subprocess.DEVNULL).returncode:
            sys.exit("xcodegen failed (brew install xcodegen)")
        derived = BUILDS / ".derived"
        print(f"Building {config}{' from ' + branch if branch else ''}… (a few minutes)")
        r = run(["xcodebuild", "-project", "BusMakro.xcodeproj", "-scheme", "BusMakro",
                 "-configuration", config, "-destination", "generic/platform=iOS",
                 "-derivedDataPath", str(derived), "-allowProvisioningUpdates",
                 f"DEVELOPMENT_TEAM={TEAM}", "-quiet", "build"], cwd=src)
        if r.returncode:
            sys.exit("Build failed (see the errors above)")
        app = derived / f"Build/Products/{config}-iphoneos/BusMakro.app"
        info = app_info(app)
        name = f"{info['version']}-{info['build']}-{config.lower()}-{datetime.now():%Y%m%d-%H%M}"
        dest = BUILDS / name
        dest.mkdir(parents=True)
        run(["ditto", str(app), str(dest / "BusMakro.app")], check=True)
        print(f"Saved {name}")
        return app_info(dest / "BusMakro.app")
    finally:
        if tmp:
            run(["git", "-C", str(REPO), "worktree", "remove", "--force", tmp])


# ---------- devices ----------

def devices():
    with tempfile.NamedTemporaryFile(suffix=".json") as f:
        run(["xcrun", "devicectl", "list", "devices", "--json-output", f.name],
            stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        try:
            data = json.load(open(f.name))
        except Exception:
            return []
    out = []
    for d in data.get("result", {}).get("devices", []):
        hw, props = d.get("hardwareProperties", {}), d.get("deviceProperties", {})
        if hw.get("platform") != "iOS":
            continue
        state = d.get("connectionProperties", {}).get("tunnelState", "")
        out.append({"id": d["identifier"], "name": props.get("name", "iPhone"),
                    "model": hw.get("marketingName", ""), "ready": state != "unavailable"})
    return out


def pick_device(devs):
    ready = [d for d in devs if d["ready"]] or devs
    if not ready:
        sys.exit("No iPhone found. Plug it in (or be on the same Wi-Fi) and unlock it.")
    if len(ready) == 1:
        return ready[0]
    for n, d in enumerate(ready, 1):
        print(f"{n:>3}  {d['name']}  {d['model']}")
    return ready[ask("Which phone", len(ready)) - 1]


def install(b, dev, launch=True):
    print(f"Installing {b['version']} ({b['build']}) {b['config']} on {dev['name']}…")
    r = run(["xcrun", "devicectl", "device", "install", "app", "--device", dev["id"], str(b["path"])],
            stdout=subprocess.DEVNULL)
    if r.returncode:
        sys.exit("Install failed. Is the phone unlocked and trusting this Mac?")
    print("Installed ✓")
    if launch:
        run(["xcrun", "devicectl", "device", "process", "launch", "--device", dev["id"], BUNDLE],
            stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)


# ---------- menu ----------

def ask(prompt, top, default=1):
    while True:
        s = input(f"{prompt} [1-{top}, Enter = {default}, q = quit]: ").strip().lower()
        if s == "q":
            sys.exit(0)
        if not s:
            return default
        if s.isdigit() and 1 <= int(s) <= top:
            return int(s)


def menu():
    builds = find_builds()
    show_builds(builds)
    print(f"{'':>3}  b = build a new Debug   r = build a new Release")
    s = input("Install which build? [Enter = 1, q = quit]: ").strip().lower()
    if s == "q":
        return
    if s in ("b", "r"):
        b = build("debug" if s == "b" else "release")
    else:
        if not builds:
            return
        n = int(s) if s.isdigit() and 1 <= int(s) <= len(builds) else 1
        b = builds[n - 1]
    install(b, pick_device(devices()))


def main():
    ap = argparse.ArgumentParser(prog="busmakro-install", description=__doc__,
                                 formatter_class=argparse.RawDescriptionHelpFormatter)
    sub = ap.add_subparsers(dest="cmd")
    sub.add_parser("list")
    sub.add_parser("devices")
    pb = sub.add_parser("build")
    pb.add_argument("config", nargs="?", default="debug", choices=["debug", "release"])
    pb.add_argument("--branch")
    pb.add_argument("--install", action="store_true", help="install it right after")
    pi = sub.add_parser("install")
    pi.add_argument("n", nargs="?", type=int, default=1)
    a = ap.parse_args()

    if a.cmd == "list":
        show_builds(find_builds())
    elif a.cmd == "devices":
        for d in devices():
            print(f"{d['name']}  {d['model']}  {'ready' if d['ready'] else 'not connected'}  {d['id']}")
    elif a.cmd == "build":
        b = build(a.config, a.branch)
        if a.install:
            install(b, pick_device(devices()))
    elif a.cmd == "install":
        builds = find_builds()
        if not 1 <= a.n <= len(builds):
            sys.exit("No such build; see  busmakro-install list")
        install(builds[a.n - 1], pick_device(devices()))
    else:
        menu()


if __name__ == "__main__":
    try:
        main()
    except KeyboardInterrupt:
        print()
