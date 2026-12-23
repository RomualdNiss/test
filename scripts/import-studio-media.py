#!/usr/bin/env python3
"""Importe dans l'app les dessins d'exercices du FADIO Studio (visuels originaux, sans GymVisual).

Source : `<studio>/app-webp/` (deux poses de 1024 px, une vignette de 240 px, et une vraie animation pour
quelques mouvements), décrite par `manifest.json`. Écrit `Fadio/Resources/ExerciseMedia/` :

    <id>-0.webp, <id>-1.webp   pose de départ et pose finale, réduites à 640 px
    <id>-p.webp                vignette
    <id>.webp                  animation complète, seulement si le Studio en fournit une
    index.json                 [{"id", "key", "exerciseId"}] : l'app retrouve l'exercice par son identifiant exact

Usage : python scripts/import-studio-media.py [--studio CHEMIN]   (demande Pillow)
"""

import argparse
from concurrent.futures import ThreadPoolExecutor
import json
import os
import shutil

from PIL import Image

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
DEST = os.path.join(ROOT, "Fadio", "Resources", "ExerciseMedia")
DEFAULT_STUDIO = os.path.join(os.path.expanduser("~"), "Documents", "FitTrack-Pilote", "pilote", "Studio")
SIZE = 640
QUALITY = 76


def still(source, target):
    with Image.open(source) as image:
        image.convert("RGB").resize((SIZE, SIZE), Image.LANCZOS).save(target, "WEBP", quality=QUALITY, method=5)


def animation(source, target):
    frames, durations = [], []
    with Image.open(source) as image:
        for index in range(image.n_frames):
            image.seek(index)
            image.load()
            durations.append(image.info.get("duration", 100))
            frames.append(image.convert("RGB").resize((SIZE, SIZE), Image.LANCZOS))
    frames[0].save(target, "WEBP", save_all=True, append_images=frames[1:], duration=durations, loop=0, quality=QUALITY, method=4)


def main():
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--studio", default=os.environ.get("FADIO_STUDIO", DEFAULT_STUDIO))
    source = os.path.join(parser.parse_args().studio, "app-webp")
    with open(os.path.join(source, "manifest.json"), encoding="utf-8-sig") as handle:
        items = json.load(handle)["items"]
    for field in ("id", "key", "exerciseId"):
        if len({item[field] for item in items}) != len(items):
            raise SystemExit(f"manifeste : « {field} » en double")

    os.makedirs(DEST, exist_ok=True)

    def export(item):
        base = os.path.join(DEST, item["id"])
        still(os.path.join(source, item["start"]), base + "-0.webp")
        still(os.path.join(source, item["end"]), base + "-1.webp")
        shutil.copyfile(os.path.join(source, item["preview"]), base + "-p.webp")
        if item.get("animation"):
            animation(os.path.join(source, item["animation"]), base + ".webp")

    with ThreadPoolExecutor(max_workers=max(2, (os.cpu_count() or 4) // 2)) as pool:
        list(pool.map(export, items))
    index = [{"id": i["id"], "key": i["key"], "exerciseId": i["exerciseId"].lower()} for i in items]
    with open(os.path.join(DEST, "index.json"), "w", encoding="utf-8", newline="\n") as handle:
        json.dump(index, handle, ensure_ascii=False, separators=(",", ":"))
        handle.write("\n")
    names = os.listdir(DEST)
    print(f"{len(items)} exercices, {len(names)} fichiers, {sum(os.path.getsize(os.path.join(DEST, n)) for n in names) / 1e6:.1f} Mo")


if __name__ == "__main__":
    main()
