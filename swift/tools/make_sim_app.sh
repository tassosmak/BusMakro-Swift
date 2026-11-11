#!/bin/sh
# Makes "BusMakro Simulator.app" in /Applications: double-click → Terminal with the version menu.
here="$(cd "$(dirname "$0")" && pwd)"
osacompile -o "/Applications/BusMakro Simulator.app" -e "tell application \"Terminal\"
  do script \"/usr/bin/python3 '$here/busmakro_sim.py'; exit\"
  activate
end tell"
icon="$here/../BusMakroApp/Shared/Assets.xcassets/AppIcon.appiconset"
png=$(ls "$icon"/*.png 2>/dev/null | head -1)
if [ -n "$png" ]; then
  sips -s format icns "$png" --out "/Applications/BusMakro Simulator.app/Contents/Resources/applet.icns" >/dev/null
fi
echo "Made /Applications/BusMakro Simulator.app"
