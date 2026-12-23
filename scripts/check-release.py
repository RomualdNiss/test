"""Contrôles communs au build sans signature et à la véritable archive."""
import json
from pathlib import Path
import plistlib
import sys

app = Path(sys.argv[1])
widget = app / "PlugIns/FadioWidgets.appex"


def read(path):
    return plistlib.loads(path.read_bytes())


def require(valid, label):
    if not valid:
        raise SystemExit(f"Release invalide — {label}")


main = read(app / "Info.plist")
for bundle, suffix in [(app, ""), (widget, ".widgets")]:
    info = read(bundle / "Info.plist")
    require(info["CFBundleIdentifier"] == "fr.pixelprestige.fadio.test" + suffix, bundle.name)
    require(info["CFBundleShortVersionString"] == "0.1.0", "version")
    require(info["CFBundleVersion"] == main["CFBundleVersion"], "numéro de build")
    require(info["ITSAppUsesNonExemptEncryption"] is False, "chiffrement")
    privacy = read(bundle / "PrivacyInfo.xcprivacy")
    require(privacy["NSPrivacyTracking"] is False and not privacy.get("NSPrivacyTrackingDomains"), "suivi")
    binary = (bundle / info["CFBundleExecutable"]).read_bytes()
    require(b"-FadioDemo" not in binary, "argument de démonstration")

require(main["CFBundleDisplayName"] == "Fadio App", "nom de test")
require(main["CFBundleURLTypes"][0]["CFBundleURLSchemes"] == ["fadiotest"], "liens de test")
require(main["FadioAPIBaseURL"] == "https://fit-track-eight-iota.vercel.app/api/v2", "API")
for permission in ("NSCameraUsageDescription", "NSHealthShareUsageDescription", "NSHealthUpdateUsageDescription",
                   "NSMicrophoneUsageDescription", "NSSpeechRecognitionUsageDescription"):
    require(main.get(permission, "").strip(), permission)
# Les dessins d'exercices : tous présents, et aucun média d'un autre éditeur.
media = app / "ExerciseMedia"
index = json.loads((media / "index.json").read_text(encoding="utf-8"))
require(len(index) >= 1426, "index des dessins d'exercices")
for item in index:
    for suffix in ("-0", "-1", "-p"):
        require((media / f"{item['id']}{suffix}.webp").is_file(), f"dessin {item['id']}{suffix}")
require(not list(app.rglob("*.gif")), "GIF tiers")
if "--signed" in sys.argv:
    require(main.get("FadioSupabaseURL", "").startswith("https://") and main.get("FadioSupabaseAnonKey"), "Supabase")
print("Version Release et extension vérifiées.")
