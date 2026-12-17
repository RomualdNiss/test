# Fadio

App iOS native (SwiftUI, iOS 17+) du produit FitTrack.

- **Proposition de phase 0 :** [docs/phase-0-proposition.md](docs/phase-0-proposition.md)
- **`Packages/FadioCore`** : le cœur sans interface. Il se teste partout, y compris sous Linux :
  `swift test --package-path Packages/FadioCore`
- **L'app :** le projet Xcode est décrit dans `project.yml`.
  Pour l'ouvrir : `brew install xcodegen && xcodegen generate && open Fadio.xcodeproj`
- **CI :** `.github/workflows/ci.yml`. Le cœur passe sous Linux, puis l'app est compilée et testée sur un simulateur iPhone (macOS).
- **Configuration :** `Config/App.xcconfig`. L'API pointe sur `https://fittrack.pixelprestige.fr/api/v2`.
- **Secrets** (URL Supabase, clé `anon`) : copie `Config/Secrets.example.xcconfig` en `Config/Secrets.xcconfig` (ignoré par git), puis remplis-le. Sans lui, l'app affiche l'écran « Configuration incomplète ».
- **Textes :** tout passe par `Fadio/Resources/Localizable.xcstrings` (fr puis en). `python3 scripts/check-strings.py` refuse un texte en dur ou une clé non traduite.
