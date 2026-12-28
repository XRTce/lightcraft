#!/usr/bin/env python3
"""Print the SideStore / AltStore source for one release: sidestore-source.py IPA VERSION BUILD OWNER/REPO TAG"""

import datetime
import json
import os
import sys

ipa, version, build, repo, tag = sys.argv[1:]
print(json.dumps({
    "name": "LightCraft for iPad",
    "identifier": "io.github.xrtce.LightCraftPad.source",
    "apps": [{
        "name": "LightCraft",
        "bundleIdentifier": "io.github.xrtce.LightCraftPad",
        "developerName": repo.split("/")[0],
        "localizedDescription": "Photo library and raw developer. Community iPad app on the open-source LightCraft engine.",
        "iconURL": f"https://raw.githubusercontent.com/{repo}/{tag}/assets/app-icon/lightcraft-1024.png",
        "versions": [{
            "version": version,
            "buildVersion": build,
            "date": datetime.date.today().isoformat(),
            "downloadURL": f"https://github.com/{repo}/releases/download/{tag}/{os.path.basename(ipa)}",
            "size": os.path.getsize(ipa),
            "minOSVersion": "26.0",
        }],
        "appPermissions": {"entitlements": [], "privacy": {}},
    }],
}, indent=2))
