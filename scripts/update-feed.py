"""Refresh the Leaf source from the two published release archives."""
import json
import plistlib
import sys
import zipfile
from pathlib import Path

tag, date = sys.argv[1:]
feed = Path("app-repo.json")
repo = json.loads(feed.read_text())
for app in repo["apps"]:
    ipa = Path("packages") / (app["name"] + ".ipa")
    with zipfile.ZipFile(ipa) as archive:
        manifest, = [n for n in archive.namelist()
                     if n.startswith("Payload/") and n.endswith(".app/Info.plist") and n.count("/") == 2]
        info = plistlib.loads(archive.read(manifest))
    if info["CFBundleIdentifier"] != app["bundleIdentifier"]:
        raise ValueError(f"Unexpected bundle identifier in {ipa}")
    version = info["CFBundleShortVersionString"]
    if app.get("version") == version:
        continue
    item = dict(version=version, date=date, size=ipa.stat().st_size,
                downloadURL=f"https://github.com/JackTYM/Leaf/releases/download/{tag}/{ipa.name}")
    app["versions"].insert(0, item)
    app.update(version=version, versionDate=date, size=item["size"], downloadURL=item["downloadURL"])
feed.write_text(json.dumps(repo, indent=2) + "\n")
