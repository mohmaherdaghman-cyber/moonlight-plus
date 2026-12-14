"""Build a SideStore / AltStore source (source.json) from this repo's GitHub Releases.

Usage: make_source.py releases.json owner/repo out.json [min_os_version]

releases.json is the output of `gh api repos/OWNER/REPO/releases`.
Used by tools/release.sh; the result is published on the gh-pages branch.
"""
import json
import sys

releases_path, repo, out_path = sys.argv[1], sys.argv[2], sys.argv[3]
min_os = sys.argv[4] if len(sys.argv) > 4 else "16.0"
owner, name = repo.split("/")
pages = f"https://{owner}.github.io/{name}"
bundle_id = f"com.{owner}.moonlightplus".lower()

versions = []
for rel in json.load(open(releases_path, encoding="utf-8")):
    if rel.get("draft") or rel.get("prerelease"):
        continue
    ipa = next((a for a in rel.get("assets", []) if a["name"].endswith(".ipa")), None)
    if not ipa:
        continue
    versions.append({
        "version": rel["tag_name"].lstrip("v"),
        "date": rel["published_at"],
        "localizedDescription": (rel.get("body") or "")[:4000],
        "downloadURL": ipa["browser_download_url"],
        "size": ipa["size"],
        "minOSVersion": min_os,
    })

app = {
    "name": "Moonlight+",
    "bundleIdentifier": bundle_id,
    "developerName": owner,
    "subtitle": "Touch-first Moonlight for iPad",
    "localizedDescription": "A fork of Moonlight for iOS/iPadOS focused on full touch control of a Windows PC: soft-keyboard typing in any language, two-finger scrolling, gestures and more. Based on moonlight-ios (GPL-3.0).",
    "iconURL": f"{pages}/icon.png",
    "tintColor": "#8E3CDC",
    "category": "utilities",
    "versions": versions,
    "appPermissions": {
        "entitlements": [],
        "privacy": {
            "NSLocalNetworkUsageDescription": "Moonlight+ uses the local network to connect to your PC for streaming."
        },
    },
}
if versions:
    # Legacy single-version fields, for older SideStore/AltStore builds.
    latest = versions[0]
    app.update({
        "version": latest["version"],
        "versionDate": latest["date"],
        "versionDescription": latest["localizedDescription"],
        "downloadURL": latest["downloadURL"],
        "size": latest["size"],
    })

source = {
    "name": "Moonlight+",
    "identifier": f"{bundle_id}.source",
    "sourceURL": f"{pages}/source.json",
    "iconURL": f"{pages}/icon.png",
    "website": f"https://github.com/{repo}",
    "tintColor": "#8E3CDC",
    "apps": [app],
    "news": [],
}

with open(out_path, "w", encoding="utf-8", newline="\n") as f:
    json.dump(source, f, indent=2, ensure_ascii=False)
    f.write("\n")
print(f"{len(versions)} version(s) written to {out_path}")
