# BusMakro tools

Scripts that build the app's bundled data, install builds, and make store art.
Full descriptions and commands: [Documentation/Tools.md](../Documentation/Tools.md).

| Script | Purpose |
|---|---|
| `build_rail.py` | Metro and tram data (`Rail.json`) from STASY's GTFS |
| `rail_shapes.py` | Metro and tram tracks (`RailShapes.json`) from OpenStreetMap |
| `station_exits.py` | Station entrances, lifts and bus-stop accessibility from OpenStreetMap (`--thessaloniki` too) |
| `suburban_shapes.py` | Proastiakos tracks and stations from OpenStreetMap |
| `thess_metro.py` | Thessaloniki metro lines from OpenStreetMap |
| `busmakro_install.py` | Install a build on a connected iPhone |
| `busmakro_sim.py`, `make_sim_app.sh` | Run a version in the iOS Simulator |
| `setup.py`, `launcher.py` | py2app bundle of the installer |
| `icon_layers.py` | The icon's foreground layers |
| `promo_video.py` | App Store promo videos |
