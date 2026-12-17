#!/usr/bin/env python3
"""Vérifie qu'aucun texte n'est écrit en dur dans l'app et que chaque clé est traduite.

- Tout littéral passé à un composant qui affiche du texte (Text, Button, Label…) doit être une clé
  (`domaine.nom`), pas une phrase.
- Toute clé utilisée dans le code doit exister dans Localizable.xcstrings, en français ET en anglais.
- Les clés du catalogue que le code n'utilise plus sont signalées (avertissement).

Usage : python3 scripts/check-strings.py [--list]
"""
import json
import pathlib
import subprocess
import re
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent
SOURCE_DIRS = [ROOT / "Fadio", ROOT / "FadioWidgets", ROOT / "FadioShared"]
CATALOG = ROOT / "Fadio" / "Resources" / "Localizable.xcstrings"
LANGUAGES = ("fr", "en")

CALL_SITES = (
    "Text", "Label", "Button", "Toggle", "TextField", "SecureField", "Section", "Picker",
    "LabeledContent", "Stepper", "DatePicker", "ContentUnavailableView", "ProgressView",
    "navigationTitle", "alert", "confirmationDialog", "LocalizedStringKey", "LocalizedStringResource",
    "Menu", "Link", "NavigationLink", "ShareLink", "Gauge", "Tab", "TextEditor", "accessibilityHint",
    "accessibilityValue", "accessibilityLabel", "help", "IntentDescription", "ControlWidgetButton",
    "ControlWidgetToggle", "configurationDisplayName", "description", "badge",
)
KEY = re.compile(r"^[a-z][a-zA-Z0-9]*(\.[a-zA-Z0-9]+)+( %)*$")


def string_literals(source):
    """Rend (position, contenu) de chaque littéral "…", interpolations comprises."""
    i, n = 0, len(source)
    while i < n:
        if source.startswith("//", i):
            i = source.find("\n", i)
            if i < 0:
                return
            continue
        if source[i] == '"' and not source.startswith('"""', i):
            start, i, depth, out = i, i + 1, 0, []
            while i < n:
                ch = source[i]
                if depth == 0 and ch == '"':
                    break
                if source.startswith("\\(", i) and depth == 0:
                    depth, i = 1, i + 2
                    out.append("%")
                    continue
                if depth:
                    depth += {"(": 1, ")": -1}.get(ch, 0)
                    i += 1
                    continue
                if ch == "\\":
                    out.append(source[i:i + 2])
                    i += 2
                    continue
                out.append(ch)
                i += 1
            yield start, "".join(out)
        i += 1


def normalize_catalog_key(key):
    return re.sub(r"%(lld|ld|d|@|f|\.\d+f)", "%", key)


def main():
    catalog = json.loads(CATALOG.read_text())["strings"]
    by_normal = {normalize_catalog_key(k): k for k in catalog}
    errors, used = [], set()

    paths = sorted(p for d in SOURCE_DIRS if d.exists() for p in d.rglob("*.swift"))
    for path in paths:
        source = path.read_text()
        for pos, text in string_literals(source):
            line = source.count("\n", 0, pos) + 1
            where = f"{path.relative_to(ROOT)}:{line}"
            before = source[max(0, pos - 40):pos]
            if re.search(r"(systemName|systemImage|symbol|icon|systemSymbol|imageName|kind|identifier|forKey|suiteName|category):\s*$|accessibilityIdentifier\(\s*$", before, re.I):
                continue  # nom de symbole SF ou identifiant de test, pas du texte
            owner = re.findall(r"\b(?:var|func|let|case)\s+(\w+)", source[max(0, pos - 800):pos])
            if owner and re.search(r"symbol|icon|image", owner[-1], re.I) and not re.search(r"\b(" + "|".join(CALL_SITES) + r")\(\s*$", before):
                continue  # rendu par une propriété « symbol »/« icon » : nom de symbole SF
            at_call_site = (re.search(r"\b(" + "|".join(CALL_SITES) + r")\(\s*$", before) is not None
                            or re.search(r"(LocalizedStringResource|LocalizedStringKey)\s*=\s*$|\btitle:\s*$", before) is not None)
            if re.search(r"phrases:\s*\[?\s*$|,\s*$", before) and "\\(.applicationName)" in source[pos:pos + 200]:
                continue  # phrase Siri : traduite dans AppShortcuts.xcstrings
            looks_like_key = KEY.match(text) is not None
            if at_call_site and not looks_like_key and text.strip():
                errors.append(f"{where}: texte en dur « {text} » (utilise une clé du catalogue, ou Text(verbatim:) pour une valeur)")
                continue
            if not looks_like_key:
                continue
            used.add(text)
            real = by_normal.get(text)
            if real is None:
                errors.append(f"{where}: clé « {text} » absente du catalogue")
                continue
            locs = catalog[real].get("localizations", {})
            for lang in LANGUAGES:
                if lang not in locs:
                    errors.append(f"{where}: clé « {real} » sans traduction « {lang} »")

    unused = sorted(k for k in catalog if normalize_catalog_key(k) not in used)
    if "--list" in sys.argv:
        print("\n".join(sorted(used)))
    for key in unused:
        print(f"avertissement : clé inutilisée « {key} »")
    for error in errors:
        print(f"::error::{error}" if "GITHUB_ACTIONS" in __import__("os").environ else f"erreur : {error}")
    print(f"{len(used)} clés utilisées, {len(catalog)} dans le catalogue, {len(errors)} erreur(s).")
    up_to_date = subprocess.run([sys.executable, str(ROOT / "scripts" / "build-strings.py"), "--check"]).returncode == 0
    return 1 if errors or not up_to_date else 0


if __name__ == "__main__":
    sys.exit(main())
