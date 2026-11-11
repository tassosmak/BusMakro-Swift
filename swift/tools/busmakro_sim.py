#!/usr/bin/env python3
"""busmakro-sim: pick a BusMakro version and run it in the iOS Simulator.

  busmakro-sim              menu: pick a version, it's built (once) and opened
  busmakro-sim list         the versions it knows
  busmakro-sim run N        run version N from the list
  busmakro-sim run <commit> [debug|release]   any commit or branch

Each version is built from its commit in a temporary git worktree, so your
working copy is never touched. "Working copy" builds what's on disk now.
Builds are kept in swift/builds/sim/ and reused; the working copy is always
rebuilt.
"""
import os, plistlib, re, shutil, subprocess, sys, tempfile
from pathlib import Path

REPO = Path(os.environ.get("BUSMAKRO_REPO", Path(__file__).resolve().parents[2]))
CACHE = REPO / "swift" / "builds" / "sim"
BUNDLE = "com.tassosmak.busmakro"

# The builds that went to App Store Connect, newest first.
RELEASES = [
    ("1.1 (3)  TestFlight", "82a5bab", "release"),
    ("1.0 (3)  App Store", "7ea7b46", "release"),
]


def run(cmd, **kw):
    return subprocess.run(cmd, text=True, **kw)


def out(cmd):
    return run(cmd, capture_output=True).stdout.strip()


def versions():
    head = out(["git", "-C", str(REPO), "rev-parse", "--short", "HEAD"])
    v = [("Working copy (latest, uncommitted)", None, "debug"),
         ("Working copy  App Store setup", None, "release"),
         (f"Last commit {head}", head, "debug")]
    return v + RELEASES


# ---------- simulator ----------

def simulators():
    """Available iPhones, booted ones first."""
    text = out(["xcrun", "simctl", "list", "devices", "available"])
    sims, runtime = [], ""
    for line in text.splitlines():
        if line.startswith("--"):
            runtime = line.strip("- ").replace("iOS ", "")
            continue
        m = re.match(r"\s+(iPhone[^(]*)\(([0-9A-F-]{36})\) \((\w+)\)", line)
        if m:
            sims.append({"name": m[1].strip(), "id": m[2], "booted": m[3] == "Booted",
                         "ios": runtime})
    return sorted(sims, key=lambda s: not s["booted"])


def pick_sim():
    sims = simulators()
    if not sims:
        sys.exit("No iPhone simulators. Add one in Xcode → Window → Devices and Simulators.")
    booted = [s for s in sims if s["booted"]]
    if len(booted) == 1:
        return booted[0]
    for n, s in enumerate(sims[:12], 1):
        print(f"{n:>3}  {s['name']}  iOS {s['ios']}{'  (on)' if s['booted'] else ''}")
    return sims[ask("Which simulator", min(len(sims), 12)) - 1]


# ---------- build ----------

def build(commit, config):
    config = config.capitalize()
    key = f"{commit}-{config.lower()}" if commit else None
    if key and (CACHE / key / "BusMakro.app").exists():
        print(f"Using the saved build of {commit}")
        return CACHE / key / "BusMakro.app"

    tmp = None
    src = REPO / "swift" / "BusMakroApp"
    if commit:
        tmp = tempfile.mkdtemp(prefix="busmakro-sim-")
        if run(["git", "-C", str(REPO), "worktree", "add", "--detach", "-q", tmp, commit]).returncode:
            sys.exit(f"Couldn't check out {commit}")
        src = Path(tmp) / "swift" / "BusMakroApp"
    derived = CACHE / ".derived" / (key or f"working-{config.lower()}")
    try:
        if run(["xcodegen", "-q"], cwd=src, stdout=subprocess.DEVNULL).returncode:
            sys.exit("xcodegen failed (brew install xcodegen)")
        print(f"Building {config}{' of ' + commit if commit else ''}… (a few minutes the first time)")
        r = run(["xcodebuild", "-project", "BusMakro.xcodeproj", "-scheme", "BusMakro",
                 "-configuration", config, "-destination", "generic/platform=iOS Simulator",
                 "-derivedDataPath", str(derived), "-quiet", "build"], cwd=src)
        if r.returncode:
            sys.exit("Build failed (see the errors above)")
        app = derived / f"Build/Products/{config}-iphonesimulator/BusMakro.app"
        if not key:
            return app
        dest = CACHE / key
        dest.mkdir(parents=True, exist_ok=True)
        run(["ditto", str(app), str(dest / "BusMakro.app")], check=True)
        shutil.rmtree(derived, ignore_errors=True)  # the saved .app is all we need
        return dest / "BusMakro.app"
    finally:
        if tmp:
            run(["git", "-C", str(REPO), "worktree", "remove", "--force", tmp])


def launch(app, fresh):
    sim = pick_sim()
    sid = sim["id"]
    if not sim["booted"]:
        print(f"Starting {sim['name']}…")
        run(["xcrun", "simctl", "boot", sid])
    run(["open", "-a", "Simulator"])
    run(["xcrun", "simctl", "terminate", sid, BUNDLE], capture_output=True)
    if fresh:
        run(["xcrun", "simctl", "uninstall", sid, BUNDLE], capture_output=True)
    if run(["xcrun", "simctl", "install", sid, str(app)]).returncode:
        sys.exit("Install failed")
    with open(app / "Info.plist", "rb") as f:
        p = plistlib.load(f)
    run(["xcrun", "simctl", "launch", sid, BUNDLE], capture_output=True)
    print(f"Running BusMakro {p.get('CFBundleShortVersionString')} on {sim['name']} ✓")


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


def show(vs):
    for n, (name, commit, config) in enumerate(vs, 1):
        saved = commit and (CACHE / f"{commit}-{config}" / "BusMakro.app").exists()
        print(f"{n:>3}  {name:<38}{config.capitalize():<9}{'saved' if saved else ''}")


def run_version(name, commit, config):
    app = build(commit, config)
    s = input("Keep the simulator's data (favourites, settings)? [Y/n]: ").strip().lower()
    launch(app, fresh=(s == "n"))


def main():
    a = sys.argv[1:]
    vs = versions()
    if a[:1] == ["list"]:
        show(vs)
    elif a[:1] == ["run"] and len(a) > 1:
        if a[1].isdigit() and 1 <= int(a[1]) <= len(vs):
            run_version(*vs[int(a[1]) - 1])
        else:
            run_version(a[1], a[1], a[2] if len(a) > 2 else "release")
    elif a:
        print(__doc__)
    else:
        print("BusMakro in the Simulator\n")
        show(vs)
        print(f"{'':>3}  or type a commit / branch name")
        s = input("Run which? [Enter = 1, q = quit]: ").strip()
        if s.lower() == "q":
            return
        if s and not s.isdigit():
            c = input("Debug or Release? [d/R]: ").strip().lower()
            return run_version(s, s, "debug" if c == "d" else "release")
        n = int(s) if s.isdigit() and 1 <= int(s) <= len(vs) else 1
        run_version(*vs[n - 1])


if __name__ == "__main__":
    try:
        main()
    except KeyboardInterrupt:
        print()
