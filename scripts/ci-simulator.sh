#!/usr/bin/env bash
# Affiche la destination xcodebuild du simulateur iPhone le plus récent disponible
# (les noms d'appareils changent d'une image macOS à l'autre : on ne les code pas en dur).
set -euo pipefail
xcrun simctl list devices available --json | python3 -c '
import json, sys
best = None
for runtime, devices in json.load(sys.stdin)["devices"].items():
    if ".iOS-" not in runtime:
        continue
    version = tuple(int(x) for x in runtime.split(".iOS-")[1].split("-"))
    for device in devices:
        if device["name"].startswith("iPhone") and (best is None or version > best[0]):
            best = (version, device["udid"], device["name"])
if best is None:
    sys.exit("Aucun simulateur iPhone disponible")
print("Simulateur : %s, iOS %s" % (best[2], ".".join(map(str, best[0]))), file=sys.stderr)
print("platform=iOS Simulator,id=%s" % best[1])
'
