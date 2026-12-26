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

- Base : `https://fit-track-eight-iota.vercel.app/api/v2`. Les chemins de `APIRequest` sont relatifs à `/api/v2` et commencent par `/`.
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
- Après chaque vidage réussi de la file, `AppModel.syncGeneration` augmente : un écran s'y abonne (`.task(id: app.syncGeneration)`) pour se recharger.
- Aperçus SwiftUI et tests : `FadioContext.stub(StubSender())` (réponses par « MÉTHODE /chemin », sinon hors ligne) et `RecordingWriter`.

## Coquille et points d'entrée

La coquille (`Fadio/Shell`, `Fadio/App`) est commune ; ne la modifier qu'en accord avec l'intégrateur. Dans l'environnement SwiftUI :
`@Environment(AppModel.self)` (compte, profil, synchro, `signOut`, `deleteAccount`, `reloadProfile`),
`@Environment(AppRouter.self)` (onglet, feuilles, plein écran, séance en direct),
`@Environment(\.fadioContext)` (lecture, écriture, jour).

Navigation (iOS 26) : `TabView` à quatre onglets — Aujourd'hui (`TodayScreen`), Entraînement (`TrainingScreen`), Nutrition (`NutritionScreen`), Social (`SocialScreen`) — plus la recherche (`SearchScreen`, rôle `.search`). La barre se réduit au défilement ; l'accessoire du bas montre la séance réduite (`LiveWorkoutCapsule`) ou ouvre le panneau d’actions (`TodaySheet.actions`). La barre Fadio y note, cherche et répond : `BarPhrase` lit la phrase sur l’iPhone (jour, plusieurs choses, questions `BarQuestion`), `BarResults` montre dessous ce qui va être noté ou trouvé, et les écrans de l’app viennent de `AppDestinations`, partagés avec l’onglet Recherche. Champ vide : habitudes de l’heure et gestes rapides. Le profil (`YouScreen`) n'est plus un onglet : l'avatar d'Aujourd'hui le pousse (`router.showProfile()`, lien `fadiotest://profile` ; les anciens liens `week` et `you` restent acceptés). Les écrans sans paramètre ajoutés par la refonte (énergie, projection du poids, exercices, recettes, défis, classement…) s'ouvrent par `fadiotest://screen/<nom>` (`AppScreen`) ; le CI en fait une capture chacun. La visite guidée (`GuidedTourCenter`) se pose par-dessus l'app après l'onboarding et se relance depuis les réglages.

Chaque domaine remplace ses vues d'entrée (fichier `<Domaine>Entry.swift`), **sans changer leurs noms ni leurs signatures** :

| Domaine | Vues d'entrée | Dossiers |
|---|---|---|
| Today (Aujourd'hui, Semaine, barre Fadio, carte Maintenant, bilans, qualité des données, brouillons ChatGPT) | `TodayScreen`, `WeekScreen`, `FadioBar`, `ActionPanelSheet`, `TodaySheetView(route:)`, `TodayFullScreenView(route:)`, `TodayDomain` | `Fadio/Today`, `FadioFeatures/Today` |
| Nutrition (journal, recherche, code-barres, photo IA, recettes, aliments perso) | `NutritionScreen`, `NutritionSheetView(route:)`, `NutritionFullScreenView(route:)`, `NutritionDomain` | `Fadio/Nutrition`, `FadioFeatures/Nutrition` |
| Workout (séance en direct, repos, programmes, catalogue, progression) | `WorkoutSheetView`, `WorkoutFullScreenView`, `LiveWorkoutScreen(start:)`, `LiveWorkoutCapsule`, `WorkoutDomain` | `Fadio/Workout`, `FadioFeatures/Workout` |
| Social | `SocialScreen`, `SocialSheetView(route:)` (`SocialSheet` : ajouter un ami, QR code, publier, qui voit mon profil…). Le profil (`SocialProfileCard`) est le même pour un ami, pour moi et dans l'aperçu. Lien `fadiotest://social/<pseudo>` : ouvre la recherche, n'envoie rien. | `Fadio/Social`, `FadioFeatures/Social` |
| You (long terme, amis, badges, classement, notifications) | `YouScreen`, `SocialScreen`, `YouSheetView(route:)`, `YouDomain` | `Fadio/You`, `FadioFeatures/You` |
| Settings (réglages, plan, profil, clé OpenAI, intégrations, Apple Santé, données) | `SettingsSheetView(route:)`, `SettingsDomain` | `Fadio/Settings`, `FadioFeatures/Settings` |
| Surfaces (liens `fadiotest://`, actions rapides, Live Activity, widgets, App Intents, Centre de contrôle) | `SurfacesDomain`, extension `FadioWidgets` | `Fadio/Surfaces`, `FadioWidgets`, `FadioShared`, `FadioFeatures/Surfaces` |

Le routeur vit dans `AppModel.router` ; `AppModel.current` (fil principal) sert aux App Intents et aux liens profonds, qui s'exécutent dans le processus de l'app.
Séance en direct hors de l'app : `LiveSessionCard` (`FadioFeatures/Surfaces/WorkoutSurface.swift`, testée) est la même carte pour l'écran verrouillé, la Dynamic Island et le widget Séance (déposée dans le groupe d'apps par `WorkoutWidgetStore`). Le tour d'un superset ou d'un triset est `LiveRound`. La fin du repos est une notification avec boutons (`Fadio/Workout/RestNotifier.swift`). Les vues des widgets sont aussi compilées dans `FadioTests`, qui les dessine et vérifie la hauteur de la Live Activity (160 points au plus).

Live Activity de séance : `FadioShared/WorkoutActivity.swift` est le contrat (attributs, état, actions). L'agent Workout démarre, met à jour et termine l'activité et branche `WorkoutActivityBridge.handler` ; l'agent Surfaces dessine l'activité (îlot dynamique, écran verrouillé) et écrit les `LiveActivityIntent` qui appellent `WorkoutActivityBridge.perform`.

Présentations : la coquille n'en montre qu'une à la fois. Un domaine peut appeler `router.present(...)` ou `router.startWorkout(...)` juste après avoir fermé une feuille ou un plein écran : la coquille ferme d'abord, attend la fin de l'animation, puis présente.

Un `…Domain` est un `ViewModifier` posé une fois à la racine connectée : il y injecte les objets partagés du domaine (`.environment(...)`) et lance ses tâches de fond.
Un domaine n'écrit que dans ses dossiers et son fragment de textes `Fadio/Resources/Strings/<domaine>.json`. Pour afficher une donnée d'un autre domaine, lire l'API (ou ses modèles FadioCore) et ouvrir ses routes d'entrée ; jamais importer ses vues internes, sauf les vues d'entrée ci-dessus.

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

- Noms de symboles SF et identifiants : toujours après `systemImage:` / `systemName:` / `symbol:` / `icon:` / `kind:` / `identifier:` / `forKey:`, ou rendus par une propriété dont le nom contient `symbol`, `icon` ou `image` (sinon le vérificateur les prend pour des clés).
- Après avoir modifié un fragment : `python3 scripts/build-strings.py` (le vérificateur échoue si les catalogues ne sont pas à jour). Phrases Siri : fragment `AppShortcuts.json`, la clé est la phrase française avec `${applicationName}`.

## Accessibilité et design

- VoiceOver : chaque contrôle a un libellé ; les cartes regroupent leurs éléments (`.accessibilityElement(children: .combine)`) ; les graphiques ont un résumé.
- Dynamic Type : styles de texte système ; tailles fixes seulement via `@ScaledMetric`.
- Cibles ≥ 44 pt. « Réduire les animations » respecté (`@Environment(\.accessibilityReduceMotion)`).
- Design system : `Fadio/DesignSystem/` (direction artistique : `docs/redesign/03-direction-artistique.md`). Couleurs par rôle via `.fadioViolet`, `.fadioCoral`… : violet = action, énergie, lipides ; corail = effort, protéines ; bleu = eau, glucides ; ambre = séries et badges ; vert = un ÉTAT atteint. Les noms « …Fill » des assets remplissent, les autres (`Coral`, `Sky`, `Success`, `Amber`, `VioletText`) se lisent en texte. Composants : `FadioCard` (plain, tinted), `.fadioPrimary` / `.fadioSecondary` / `.fadioIcon`, `FadioRing`, `FadioSemiGauge`, `FadioProgressBar`, `FadioMacroStack`, `MascotView(pose:)`, `Haptics`, `.fadioSkeleton(_:)`. Police : SF Pro Rounded (`.fontDesign(.rounded)` posé à la racine), chiffres `.monospacedDigit()`.
- Formats : `Format.kg/cm/grams/liters/whole` (`Fadio/Shared/Formatters.swift`).

## Tests

- Mode démo : `DemoServer` (FadioFeatures/Demo) sert des données réalistes ; `DemoServerTests` vérifie que chaque écran principal se charge sans aucune lecture en échec. Tout nouvel écran qui lit l'API doit y être ajouté (et ses routes servies par `DemoServer`), sinon ses captures montreront une erreur.

- Sous Linux, une méthode de test `@MainActor` doit être `async` (sinon elle ne compile pas).
- Un test par règle métier du client (parsing de la barre, calculs d'affichage, file, routes) ; jamais de calcul que l'API fait déjà.

## Outils

- Tests du cœur : `swift test --package-path Packages/FadioCore --scratch-path <dossier à toi>` avec la chaîne Swift Linux (`/tmp/claude-0/s/884139641848/scratchpad/swift/swift-6.0.3-RELEASE-ubuntu24.04/usr/bin/swift`). Chaque agent utilise **son propre** `--scratch-path`.
- L'app et l'extension ne compilent qu'en CI (macOS). Écrire du Swift prudent : API publiques iOS 17 stables, `@available(iOS 18, *)` pour le plus récent, pas d'API devinée.
- Git : seuls les commits de l'intégrateur. Un agent ne lance ni `git commit`, ni `git push`, ni `git checkout`/`stash`/`reset`.

## Santé, joker de série et photos de progression

- **Séances vers Santé** (`Health/HealthWorkouts.swift`, `Fadio/Settings/Health/HealthKitWorkouts.swift`) : facultatif, proposé une fois par compte avant l'accueil (`HealthOfferGate`), puis réglable dans Intégrations. La liste des séances du serveur fait foi : l'app écrit les nouvelles, réécrit les corrigées et retire les supprimées, sur 30 jours et jamais avant le jour d'activation. L'identifiant de la séance est dans `HKMetadataKeyExternalUUID`. Fadio ne lit ni entraînement ni calories dans Santé.
- **Joker** (`StreakJoker`) : la règle est celle du serveur (`evaluateStreakTransition`, un jour manqué pardonné tous les 14 jours). L'app ne fait que l'afficher.
- **Photos de progression** (`You/ProgressPhotos.swift`, `Fadio/You/ProgressPhotosView.swift`) : dossier `photos-<compte>` de l'app, protégé quand l'iPhone est verrouillé et exclu de la sauvegarde. Aucun envoi au serveur.
