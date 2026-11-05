"""py2app entry: a .app has no terminal, so open Terminal and run the menu there."""
import os, shlex, subprocess

here = os.path.dirname(os.path.abspath(__file__))
script = os.path.join(here, "busmakro_install.py")
repo = os.environ.get("BUSMAKRO_REPO", "")
live = os.path.join(repo, "swift", "tools", "busmakro_install.py")
if os.path.exists(live):  # edits to the script work without rebuilding the app
    script = live
cmd = f"BUSMAKRO_REPO={shlex.quote(repo)} /usr/bin/python3 {shlex.quote(script)}; exit"
applescript = cmd.replace("\\", "\\\\").replace('"', '\\"')
subprocess.run(["osascript",
                "-e", f'tell application "Terminal" to do script "{applescript}"',
                "-e", 'tell application "Terminal" to activate'])
