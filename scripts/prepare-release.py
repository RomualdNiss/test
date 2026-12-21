"""Configuration éphémère des machines de compilation Codemagic."""
import base64
import json
import os
from pathlib import Path
import re

url = os.environ["SUPABASE_URL"].rstrip("/")
key = os.environ["SUPABASE_ANON_KEY"]
build = os.environ["PROJECT_BUILD_NUMBER"]
if not re.fullmatch(r"https://[a-z0-9]+\.supabase\.co", url):
    raise SystemExit("Adresse Supabase incorrecte")
if not re.fullmatch(r"sb_publishable_[\w-]+", key):
    if not re.fullmatch(r"[\w-]+\.[\w-]+\.[\w-]+", key):
        raise SystemExit("Clé publique attendue")
    payload = json.loads(base64.urlsafe_b64decode(key.split(".")[1] + "==="))
    if payload.get("role") != "anon" or url != f"https://{payload.get('ref')}.supabase.co":
        raise SystemExit("Clé anon incorrecte pour ce projet")
if not re.fullmatch(r"[1-9][0-9]*", build):
    raise SystemExit("Numéro de build invalide")
project = Path("project.yml")
source = project.read_text(encoding="utf-8")
version = 'CURRENT_PROJECT_VERSION: "1"'
if source.count(version) != 1:
    raise SystemExit("Version du projet introuvable ou ambiguë")
# Échouer sans écraser un éventuel fichier de développement local.
with Path("Config/Secrets.xcconfig").open("x", encoding="utf-8") as config:
    config.write("SUPABASE_URL = " + url.replace("://", ":/$()/") + "\n")
    config.write("SUPABASE_ANON_KEY = " + key + "\n")
project.write_text(source.replace(version, f'CURRENT_PROJECT_VERSION: "{build}"'), encoding="utf-8")
