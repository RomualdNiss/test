# Fadio Test

La version native utilise le bundle `fr.pixelprestige.fadio.test`, le groupe dédié `group.fr.pixelprestige.fadio.test` et les liens `fadiotest://`. Elle peut cohabiter avec Fadio sur le même iPhone. Les deux apps accèdent au même serveur FitTrack. Utiliser un compte dédié pour les essais.

App iOS native (SwiftUI, iOS 17+) du produit FitTrack : nutrition, séances, eau, poids, amis — pensée hors ligne d'abord.

- **Concept validé (phase 0) :** [docs/phase-0-proposition.md](docs/phase-0-proposition.md)
- **Règles et architecture :** [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md)

## Structure

| Dossier | Rôle |
|---|---|
| `Packages/FadioCore` → **FadioCore** | Client API (jeton, refresh sur 401, erreurs, `Idempotency-Key`), file d'écritures hors ligne, modèles et routes de toute l'API v2. |
| `Packages/FadioCore` → **FadioFeatures** | Logique des écrans, testable sous Linux : modèles de vue, barre Fadio, moteur de séance, Santé, liens profonds, serveur de démo. |
| `Fadio/` | L'app SwiftUI : coquille (`Shell`), un dossier par domaine (`Today`, `Nutrition`, `Workout`, `You`, `Settings`, `Surfaces`). |
| `FadioWidgets/` | Extension : widgets Aujourd'hui et écran verrouillé, Live Activity de séance, commandes du Centre de contrôle (iOS 18). |
| `FadioShared/` | Code commun à l'app et à l'extension (intents, contrat de la Live Activity). |
| `FadioTests/`, `FadioUITests/` | Tests de l'app et captures d'écran en mode démo. |

## Lancer

- Cœur et logique, partout (même Linux) : `swift test --package-path Packages/FadioCore`
- App : `brew install xcodegen && xcodegen generate && open Fadio.xcodeproj`
- **Secrets** (URL Supabase, clé `anon`) : copie `Config/Secrets.example.xcconfig` en `Config/Secrets.xcconfig` (ignoré par git) et remplis-le. Sans lui, l'app affiche « Configuration incomplète ». L'API pointe sur `https://fit-track-eight-iota.vercel.app/api/v2` (`Config/App.xcconfig`).
- **Mode démo** (Debug uniquement) : argument de lancement `-FadioDemo` — faux serveur local, aucun compte, rien n'est envoyé. Options : `-FadioDemoDark`, `-FadioDemoLink fadiotest://settings` (ouvre un écran).

## Textes

Un fragment par domaine dans `Fadio/Resources/Strings/*.json` (fr puis en), puis `python3 scripts/build-strings.py` génère les String Catalogs. `python3 scripts/check-strings.py` refuse un texte en dur, une clé absente ou non traduite, ou des catalogues pas à jour.

## CI (`.github/workflows/ci.yml`)

1. **Textes** (Linux) — vérificateur ci-dessus.
2. **FadioCore** (Linux) — `swift test` (≈ 440 tests).
3. **App iOS** (macOS, simulateur) — compile l'app et l'extension, lance les tests de l'app, puis prend des **captures d'écran en mode démo** (fr clair, en sombre, texte XL, écrans clés), publiées dans l'artefact `screenshots` de chaque exécution.

Le job macOS compile aussi la Release pour iPhone sans signature et lance `scripts/check-release.py`. Le contrôle vérifie les versions, l'extension embarquée, les manifestes, le chiffrement et l'absence de l'argument de démonstration.

## TestFlight

Voir le [rapport de préparation et les vérifications restantes](docs/testflight.md). Sur un Mac configuré pour signer avec Xcode, `bash scripts/testflight.sh NUMERO` archive puis **envoie** la version 0.1.0. Remplacer NUMERO par un entier supérieur au dernier numéro utilisé dans App Store Connect. Ne jamais mettre de secret dans la commande.
