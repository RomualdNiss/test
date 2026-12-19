#!/usr/bin/env python3
"""Importe dans l'app les GIF d'exercices VALIDÉS du FADIO Studio.

Seules les versions validées sont publiables (README du Studio). Le script lit la dernière revue
(`revues/<horodatage>/validation.json`, écrite par `node decisions.mjs <décisions>`) et ne copie que
ses entrées, dont la décision est « Validé » :

    <studio>/selection/<id>-<version>/fadio.gif  ->  Fadio/Resources/Exercises/<id>.gif

Il écrit aussi `Fadio/Resources/Exercises/exercise-gifs.json` (identifiant, nom anglais du jeu de
données, muscle visé, muscles secondaires, lus dans `catalogue.js`) : l'app y retrouve le GIF d'un
exercice par sa clé `gv-<id>`, le nom du fichier de `gifUrl`, ou son nom anglais.

Les GIF embarqués qui ne sont plus validés sont retirés. Sans revue, ou avec une validation vide,
le manifeste est `[]` et aucun GIF n'est embarqué.

Usage :
    python scripts/import-studio-gifs.py [--studio CHEMIN] [--revue DOSSIER] [--dry-run]
"""

import argparse
import json
import os
import re
import shutil
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
DEST = os.path.join(ROOT, "Fadio", "Resources", "Exercises")
MANIFEST = os.path.join(DEST, "exercise-gifs.json")
DEFAULT_STUDIO = os.path.join(os.path.expanduser("~"), "Documents", "FitTrack-Pilote", "pilote", "Studio")


def latest_review(studio):
    folder = os.path.join(studio, "revues")
    if not os.path.isdir(folder):
        return None
    stamps = [name for name in os.listdir(folder) if name.isdigit() and os.path.isfile(os.path.join(folder, name, "validation.json"))]
    if not stamps:
        return None
    return os.path.join(folder, max(stamps, key=int))


def load_catalogue(studio):
    """`catalogue.js` : `window.catalogue=[...]` (JSON après le signe égal)."""
    path = os.path.join(studio, "catalogue.js")
    if not os.path.isfile(path):
        return {}
    with open(path, encoding="utf-8") as handle:
        text = handle.read()
    start = text.find("[")
    end = text.rfind("]")
    if start < 0 or end < start:
        return {}
    try:
        rows = json.loads(text[start:end + 1])
    except json.JSONDecodeError:
        print("avertissement : catalogue.js illisible, manifeste sans noms", file=sys.stderr)
        return {}
    return {str(row.get("id")): row for row in rows if isinstance(row, dict) and row.get("id")}


def is_validated(entry):
    decision = entry.get("decision") or {}
    return decision.get("statut") == "Validé"


def main():
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--studio", default=os.environ.get("FADIO_STUDIO", DEFAULT_STUDIO))
    parser.add_argument("--revue", help="dossier de revue précis (par défaut : la plus récente)")
    parser.add_argument("--dry-run", action="store_true", help="affiche ce qui serait copié, sans rien écrire")
    args = parser.parse_args()

    studio = os.path.abspath(args.studio)
    review = os.path.abspath(args.revue) if args.revue else latest_review(studio)
    entries = []
    if review:
        with open(os.path.join(review, "validation.json"), encoding="utf-8") as handle:
            entries = json.load(handle)
        print(f"revue : {review} ({len(entries)} entrée(s))")
    else:
        print("aucune revue trouvée : rien n'est validé")

    catalogue = load_catalogue(studio)
    manifest = []
    copies = []
    for entry in entries:
        media_id = str(entry.get("id", ""))
        if not re.fullmatch(r"\d+", media_id):
            print(f"ignoré (identifiant inattendu) : {media_id!r}", file=sys.stderr)
            continue
        if not is_validated(entry):
            print(f"ignoré (non validé) : {media_id}", file=sys.stderr)
            continue
        source = os.path.join(studio, entry.get("folder", ""), "fadio.gif")
        if not os.path.isfile(source):
            print(f"ignoré (GIF absent) : {source}", file=sys.stderr)
            continue
        copies.append((source, os.path.join(DEST, f"{media_id}.gif")))
        row = catalogue.get(media_id, {})
        manifest.append({
            "id": media_id,
            "name": row.get("name"),
            "titre": row.get("titre") or entry.get("titre"),
            "target": row.get("target"),
            "secondary_muscles": row.get("secondary_muscles") or [],
        })

    manifest.sort(key=lambda item: item["id"])
    kept = {os.path.basename(target) for _, target in copies}
    stale = []
    if os.path.isdir(DEST):
        stale = [name for name in os.listdir(DEST) if name.endswith(".gif") and name not in kept]

    for source, target in copies:
        print(f"copie : {source} -> {target}")
    for name in stale:
        print(f"retrait (plus validé) : {name}")
    print(f"{len(copies)} GIF validé(s), {len(stale)} retiré(s)")
    if args.dry_run:
        return 0

    os.makedirs(DEST, exist_ok=True)
    for source, target in copies:
        shutil.copyfile(source, target)
    for name in stale:
        os.remove(os.path.join(DEST, name))
    with open(MANIFEST, "w", encoding="utf-8", newline="\n") as handle:
        json.dump(manifest, handle, ensure_ascii=False, indent=2)
        handle.write("\n")
    print(f"manifeste : {MANIFEST}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
