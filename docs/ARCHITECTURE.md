# Fadio — architecture et règles communes

> Ce document est **la règle** pour tout le code, humain ou agent. En cas de doute, il l'emporte.

## Modules

| Module | Contenu | Compile sous Linux ? |
|---|---|---|
| `Packages/FadioCore` → `FadioCore` | API : client, erreurs, file hors ligne, **modèles** et **routes** (`Endpoints`) | Oui |
| `Packages/FadioCore` → `FadioFeatures` | Logique des écrans : modèles de vue `@MainActor @Observable`, règles (barre Fadio, carte Maintenant, moteur de séance…), calculs d'**affichage** | Oui |
| `Fadio/` (app) | Vues SwiftUI, adaptateurs iOS (HealthKit, ActivityKit, AppIntents, VisionKit, notifications) | Non (CI macOS) |
| `FadioWidgets/` (extension) | Widgets, Live Activity, contrôles | Non (CI macOS) |

**Règle d'or :** tout ce qui peut être testé sans iPhone va dans `FadioFeatures` (ou `FadioCore`) avec des tests. Les vues restent fines : elles affichent un modèle de vue et lui transmettent les gestes.

`FadioFeatures` n'importe **jamais** SwiftUI, UIKit, HealthKit, ActivityKit, WidgetKit… Il ré-exporte `FadioCore` (`@_exported import FadioCore`). `import Observation` est autorisé (disponible sous Linux).

## API (FadioCore)

- Base : `https://fittrack.pixelprestige.fr/api/v2`. Les chemins de `APIRequest` sont relatifs à `/api/v2` et commencent par `/`.
- **Routes** : une fonction statique dans une `extension Endpoints` du domaine (`Sources/FadioCore/API/<Domaine>Endpoints.swift`). Lecture : `APIRequest.get(path, query:)`. Écriture : `try APIRequest.write(.post, path, json: body)` (clé d'idempotence ajoutée ; la file la remplace par la sienne).
- **Modèles** : `Sources/FadioCore/API/<Domaine>Models.swift`. Tolérants : tout champ facultatif est `Optional`, les nombres en `Double` (sauf compteurs/index sûrs en `Int`), les identifiants en `String` sauf quand la doc montre un entier (alors un type qui accepte les deux : `FlexibleID`). Les enums d'API ont un cas inconnu toléré (décoder la chaîne brute, exposer une propriété typée facultative) : un ajout côté serveur ne doit jamais casser l'app.
- Corps d'écriture : `struct …: Encodable` avec propriétés facultatives (les `nil` ne partent pas). Dates jour : `DayKey`. Horodatages : `String` ISO 8601.
- **Ne jamais recalculer** ce que l'API calcule (plan, objectifs du jour, statuts, kcalOut, balance, records, 1RM, niveaux…). L'app additionne seulement pour l'affichage optimiste d'un geste en attente.
- Tests : `Tests/FadioCoreTests/API/<Domaine>APITests.swift`. Décoder **les exemples de la doc** (copiés tels quels), vérifier le chemin, la méthode, la query et le corps JSON exact (encodeur `JSONCoding.encoder`, clés triées).

## Écrans (FadioFeatures + app)

- Un modèle de vue reçoit un `FadioContext` (lecture avec cache hors ligne, écriture via la file, horloge, fuseau). Jamais d'accès direct à `APIClient` ou à la file.
- **Lectures** : `context.reader.fetch(request, as:)` → `Fresh<T>` (`isStale` = valeur du cache, réseau absent). État : `Loadable<T>`.
- **Écritures** : toujours `context.writer.enqueue(request, label:, produces:)`, puis affichage optimiste. Exceptions (en ligne obligatoire, erreur montrée tout de suite) : connexion, aperçu du plan (`/goal-plan/preview`), analyse IA, recherche d'aliments, suppression du compte, export.
- Objet créé hors ligne puis réutilisé (repas → éléments, séance → exercices → séries) : `LocalID` + `produces: .init(localID:, jsonPointer:)`, puis citer `localID.rawValue` dans les chemins et corps suivants.
- **Quatre états partout** : chargement, vide, erreur (avec « Réessayer »), hors ligne (valeur en cache + bandeau). Vues communes dans `Fadio/Shared/StateViews.swift`.
- Navigation : `AppRouter` (`FadioFeatures/Navigation`). Chaque domaine possède ses enums de routes et la vue qui les affiche ; seuls les cas « d'entrée » listés dans le contrat sont utilisés par les autres domaines.

## Textes

- **Aucun texte en dur.** Les vues utilisent des clés (`domaine.nom`), `Text(verbatim:)` seulement pour des valeurs (nombres formatés, noms venant du serveur).
- Les traductions vivent dans `Fadio/Resources/Strings/<domaine>.json` :
  ```json
  { "today.title": { "fr": "Aujourd'hui", "en": "Today" },
    "sync.pending %lld": { "fr": { "one": "%lld geste en attente", "other": "%lld gestes en attente" },
                           "en": { "one": "%lld item waiting", "other": "%lld items waiting" } } }
  ```
  `python3 scripts/build-strings.py` en génère `Localizable.xcstrings` (ne jamais éditer le `.xcstrings` à la main). `python3 scripts/check-strings.py` (en CI) refuse un texte en dur, une clé absente ou non traduite.
- Clé avec valeur : `Text("home.kcal.bonus \(texte)")` → clé `home.kcal.bonus %@` ; un `Int` → `%lld`.
- Ton : tutoiement, direct, encourageant. Français d'abord, anglais ensuite.
- Les logiques de `FadioFeatures` ne produisent pas de phrases : elles rendent des valeurs typées (enums, nombres) que la vue traduit.

## Accessibilité et design

- VoiceOver : chaque contrôle a un libellé ; les cartes regroupent leurs éléments (`.accessibilityElement(children: .combine)`) ; les graphiques ont un résumé.
- Dynamic Type : styles de texte système ; tailles fixes seulement via `@ScaledMetric`.
- Cibles ≥ 44 pt. « Réduire les animations » respecté (`@Environment(\.accessibilityReduceMotion)`).
- Couleurs : `AccentColor` (violet) = tout ce qui se touche ; `Success` (vert) = un ÉTAT seulement ; `Sky`, `Coral` = données (glucides, lipides) ; `Background`, `Surface`, `Ink`. Police : SF Pro Rounded (`.fontDesign(.rounded)` posé à la racine), chiffres `.monospacedDigit()`.
- Formats : `Format.kg/cm/grams/liters/whole` (`Fadio/Shared/Formatters.swift`).

## Outils

- Tests du cœur : `swift test --package-path Packages/FadioCore --scratch-path <dossier à toi>` avec la chaîne Swift Linux (`/tmp/claude-0/s/884139641848/scratchpad/swift/swift-6.0.3-RELEASE-ubuntu24.04/usr/bin/swift`). Chaque agent utilise **son propre** `--scratch-path`.
- L'app et l'extension ne compilent qu'en CI (macOS). Écrire du Swift prudent : API publiques iOS 17 stables, `@available(iOS 18, *)` pour le plus récent, pas d'API devinée.
- Git : seuls les commits de l'intégrateur. Un agent ne lance ni `git commit`, ni `git push`, ni `git checkout`/`stash`/`reset`.
