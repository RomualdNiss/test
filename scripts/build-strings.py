#!/usr/bin/env python3
"""Génère les String Catalogs à partir des fragments `Fadio/Resources/Strings/*.json`.

- `InfoPlist.json` → `Fadio/Resources/InfoPlist.xcstrings` (textes d'autorisation, nom affiché).
- `AppShortcuts.json` → `Fadio/Resources/AppShortcuts.xcstrings` (phrases Siri ; la clé est la phrase française).
- Tous les autres fragments → `Fadio/Resources/Localizable.xcstrings`.

Format d'un fragment : { "clé": { "fr": "…", "en": "…" } } ; pluriel : { "fr": { "one": "…", "other": "…" }, … }.
Une clé définie dans deux fragments est une erreur. Ne jamais éditer les `.xcstrings` à la main.

Usage : python3 scripts/build-strings.py [--check]   (--check : échoue si les catalogues ne sont pas à jour)
"""
import json
import pathlib
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent
FRAGMENTS = ROOT / "Fadio" / "Resources" / "Strings"
LANGUAGES = ("fr", "en")
PLURAL_CATEGORIES = {"zero", "one", "two", "few", "many", "other"}


def unit(value):
    return {"stringUnit": {"state": "translated", "value": value}}


def localization(value, where):
    if isinstance(value, str):
        return unit(value)
    if isinstance(value, dict) and value and set(value) <= PLURAL_CATEGORIES and "other" in value:
        return {"variations": {"plural": {k: unit(v) for k, v in sorted(value.items())}}}
    raise SystemExit(f"{where} : valeur invalide (texte, ou pluriel avec au moins « other »)")


def catalog(entries):
    strings = {}
    for key in sorted(entries):
        value, where = entries[key]
        missing = [lang for lang in LANGUAGES if lang not in value]
        if missing:
            raise SystemExit(f"{where} : « {key} » sans {', '.join(missing)}")
        strings[key] = {
            "extractionState": "manual",
            "localizations": {lang: localization(value[lang], f"{where} « {key} » [{lang}]") for lang in sorted(value)},
        }
    return json.dumps({"sourceLanguage": "fr", "strings": strings, "version": "1.0"}, ensure_ascii=False, indent=2) + "\n"


def main():
    groups = {"Localizable": {}, "InfoPlist": {}, "AppShortcuts": {}}
    for path in sorted(FRAGMENTS.glob("*.json")):
        target = path.stem if path.stem in ("InfoPlist", "AppShortcuts") else "Localizable"
        try:
            data = json.loads(path.read_text())
        except json.JSONDecodeError as error:
            raise SystemExit(f"{path.relative_to(ROOT)} : JSON invalide ({error})")
        for key, value in data.items():
            if key in groups[target]:
                raise SystemExit(f"« {key} » est défini dans {groups[target][key][1]} et {path.relative_to(ROOT)}")
            groups[target][key] = (value, str(path.relative_to(ROOT)))

    stale = []
    for name, entries in groups.items():
        if not entries:
            continue
        out = ROOT / "Fadio" / "Resources" / f"{name}.xcstrings"
        text = catalog(entries)
        if "--check" in sys.argv:
            if not out.exists() or out.read_text() != text:
                stale.append(str(out.relative_to(ROOT)))
        else:
            out.write_text(text)
            print(f"{out.relative_to(ROOT)} : {len(entries)} clés")
    if stale:
        print("Catalogues pas à jour (lance python3 scripts/build-strings.py) : " + ", ".join(stale))
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
