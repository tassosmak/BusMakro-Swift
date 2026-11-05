"""py2app bundle for busmakro-install.

  cd swift/tools && python3 -m pip install py2app && python3 setup.py py2app
  → dist/BusMakro Installer.app  (double-click: opens Terminal with the menu)

The command line works without py2app too:  python3 busmakro_install.py
"""
import os
from setuptools import setup

REPO = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))

setup(
    name="BusMakro Installer",
    app=["launcher.py"],
    data_files=[("", ["busmakro_install.py"])],
    options={"py2app": {
        "plist": {
            "CFBundleName": "BusMakro Installer",
            "CFBundleIdentifier": "com.tassosmak.busmakro.installer",
            "CFBundleShortVersionString": "1.0",
            "LSEnvironment": {"BUSMAKRO_REPO": REPO},
        },
        "excludes": ["ctypes", "tkinter", "unittest"],
    }},
    setup_requires=["py2app"],
)
