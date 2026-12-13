#!/usr/bin/env python3
"""List which file in an IPSW is which volume, from its BuildManifest.plist.

    ipsw-volumes.py BuildManifest.plist

The manifest describes, per build identity, a set of components ("OS", "SystemVolume",
"RestoreRamDisk", ...), each with the path of the file that carries it.  That is how the
several 094-*.dmg / .dmg.aea files become "the system volume", "the app volume" and so on
without guessing from their sizes.
"""
import plistlib
import sys

def main():
    path = sys.argv[1]
    with open(path, "rb") as f:
        m = plistlib.load(f)
    print(f"ProductVersion={m.get('ProductVersion')} ProductBuildVersion={m.get('ProductBuildVersion')}")

    seen = {}
    for ident in m.get("BuildIdentities", []):
        info = ident.get("Info", {})
        name = f"{info.get('DeviceClass')} | Variant={info.get('Variant')} | RestoreBehavior={info.get('RestoreBehavior')}"
        for comp, spec in ident.get("Manifest", {}).items():
            p = spec.get("Info", {}).get("Path", "")
            if p.endswith((".dmg", ".dmg.aea")) and p not in seen:
                seen[p] = (comp, name)
        # keep only the first identity of a given "shape" to avoid repetition
    print(f"\n{'file':<46} {'component':<22} build identity")
    for p, (comp, name) in sorted(seen.items()):
        print(f"{p:<46} {comp:<22} {name}")

if __name__ == "__main__":
    main()
