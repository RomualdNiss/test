# FADIO — Phase 4 : mise en œuvre de la refonte

Ce document fixe les règles communes et le partage du code entre les lots de la refonte.
Les maquettes validées sont la référence : `docs/redesign/index.html` (prototype interactif), `01-audit.md`, `02-benchmark.md`, `03-direction-artistique.md`.

## Déjà en place (lots 0 et 1)

- Cible **iOS 26** minimum. La CI compile avec Xcode 26 (`.github/workflows/ci.yml`).
- Design system `Fadio/DesignSystem/` :
  - **Couleurs par rôle** : `.fadioViolet`, `.fadioCoral`, `.fadioSky`, `.fadioAmber`, `.fadioSuccess`, et leurs variantes `…Text` pour le texte coloré. Fonds et textes : `.fadioBackground`, `.fadioSurface`, `.fadioSurface2`, `.fadioInk`, `.fadioInk2`, `.fadioInk3`, `.fadioLine`, `.fadioTrack`.
  - **Tokens** : `MacroKind` (couleurs des macros), `LinearGradient.fadio`, `FadioSpacing` (xxs 4, xs 8, s 12, m 16, l 20, xl 24, xxl 32), `FadioRadius` (control 12, card 20, hero 28), `FadioMotion` (snappy, smooth, fill), `.fadioShadow()`.
  - **Conteneurs** : `FadioCard(style: .plain | .tinted(Color) | .hero)`, `FadioSectionHeader`, `FadioIconBadge`.
  - **Boutons** : `.fadioPrimary`, `.fadioSecondary`, `.fadioSecondaryWide`, `.fadioIcon`.
  - **Jauges** : `FadioRing`, `FadioSemiGauge`, `FadioProgressBar`, `FadioMacroStack`.
  - **Mascotte et retours** : `MascotView(pose:size:)` (18 poses, voir `MascotPose`), `Haptics`, `.fadioSkeleton(_:)`.
- Navigation :
  - quatre onglets, Aujourd'hui (`TodayScreen`), Entraînement (`TrainingScreen`), Nutrition (`NutritionScreen`) et Social (`SocialScreen`), plus la Recherche (`SearchScreen`) ;
  - l'accessoire du bas montre la séance réduite, ou ouvre le panneau d'actions (`TodaySheet.actions` → `ActionPanelSheet`) ;
  - le profil (`YouScreen`) est poussé depuis l'avatar d'Aujourd'hui (`router.showProfile()`).

## Règles communes à tous les lots

1. **Rien ne disparaît.** Chaque fonctionnalité existante garde une place, quitte à changer d'endroit. Les noms des vues d'entrée (`docs/ARCHITECTURE.md`, « Coquille et points d'entrée ») et les cas marqués CONTRAT dans les `*Routes.swift` ne changent pas.
2. **Pas de compilateur local.** Il n'y a ni Xcode ni Swift sur la machine de développement : le code n'est compilé que par la CI après l'intégration. Il faut donc écrire du Swift **sûr** :
   - API publiques connues d'iOS 26 / SwiftUI, sans API inventée ;
   - types explicites quand l'inférence est douteuse ;
   - pas de déstructuration de tuple dans les closures de `ForEach` ;
   - `@ViewBuilder` sur les `body` de `ViewModifier` qui branchent ;
   - mode de langage Swift 5 dans l'app, Swift 5.10 dans le paquet, avec `Sendable` et `@MainActor` comme dans le code existant ;
   - en cas de doute, imiter le code voisin qui compile déjà.
3. **Aucune commande git** (ni commit, ni checkout, ni stash, ni reset) : l'intégrateur s'en charge.
4. **Aucun texte en dur** :
   - les vues utilisent des clés `domaine.nom` déclarées dans `Fadio/Resources/Strings/<fichier>.json`, en `fr` puis `en`, avec le pluriel au format existant ;
   - `Text(verbatim:)` est réservé aux valeurs (nombres, noms) ;
   - les noms de symboles passent par un argument étiqueté `systemImage:`, `systemName:`, `symbol:` ou `icon:`, ou par une propriété dont le nom contient `symbol`, `icon` ou `image` ;
   - le contrôle est `PYTHONUTF8=1 python scripts/check-strings.py`, qui doit finir sur « 0 erreur(s) » ; il faut ensuite lancer `PYTHONUTF8=1 python scripts/build-strings.py` ;
   - les fichiers `.xcstrings` générés ne s'éditent jamais à la main.
5. **Accessibilité** :
   - libellés VoiceOver sur tout ce qui n'est pas du texte ;
   - Dynamic Type jusqu'aux tailles d'accessibilité, avec des mises en page qui passent en colonne ;
   - cibles de 44 pt au minimum ;
   - `accessibilityReduceMotion` respecté ;
   - une valeur chiffrée toujours écrite à côté d'une jauge (règle de contraste de la DA).
6. **Direction artistique** (`03-direction-artistique.md`) :
   - **couleurs** : violet = action, énergie et lipides ; corail = effort et protéines ; bleu = eau et glucides ; ambre = séries et badges, jamais une macro ; vert = un état atteint ;
   - **dégradé** : il ne s'emploie que sur l'orbe, le widget héros et le mode séance ;
   - **mascotte** : une seule à l'écran, 96 pt au plus dans les écrans de données, jamais dans les listes ;
   - **habillage** : rayons 12, 20 et 28, fond lavande `.fadioBackground`, cartes `.fadioSurface` avec `.fadioShadow()`, chiffres en `.monospacedDigit()`.
7. **Données** :
   - **API d'abord.** Les modèles et endpoints FadioCore existants priment. Si le backend FitTrack a la route mais pas le client iOS, on ajoute l'endpoint dans le fichier API de son domaine. Le backend de référence est `C:\Users\romua\Documents\travail\Test\Fadio-backend-reference` (routes : `src/docApi/apiCatalog.js`).
   - **Sans backend, sur l'appareil.** Une fonctionnalité qui n'a pas de backend (jeûne, cycle, mode vacances, liste de courses, ordre des widgets…) se garde sur l'appareil, dans un petit store testable de FadioFeatures (`UserDefaults` injecté, comme `TodayMemory`). L'écran le dit sobrement (« sur cet iPhone »).
   - **Les défis.** Ils dépendent d'un backend absent : ils sont locaux ou en démo, et marqués comme tels.
   - **La logique** (calculs, règles, tris, formats) vit dans `Packages/FadioCore/Sources/FadioFeatures/<Domaine>`, sans SwiftUI ni UIKit, et elle est testée.
8. **Mode démo** (captures CI) : les réponses de démo d'un lot vont dans `Packages/FadioCore/Sources/FadioFeatures/Demo/DemoServer+<Lot>.swift`, au format « MÉTHODE /chemin ». Ces fichiers sont déjà créés. Une réponse ajoutée remplace une réponse commune de même clé.
9. **Tests** :
   - chaque lot ajoute `Packages/FadioCore/Tests/FadioFeaturesTests/<Lot>RedesignTests.swift`, en XCTest compatible Linux ;
   - les tests existants qui changent de comportement sont mis à jour, sans être affaiblis ;
   - `DemoServerTests` vérifie que les JSON de démo se décodent.

## Partage du code (qui modifie quoi)

| Lot | Possède (modifie librement) | Peut lire, ne modifie pas |
|---|---|---|
| **Intégrateur** | `Fadio/Shell`, `Fadio/App`, `Fadio/DesignSystem` (fichiers existants), `Navigation/AppRouter.swift`, `Surfaces/DeepLink.swift`, `FadioUITests`, `project.yml`, `.github`, `*.xcstrings`, `shell.json`, `docs/ARCHITECTURE.md` | — |
| **2 · Aujourd'hui** | `Fadio/Today/**` (y compris `WeekTabView`, `ActionPanelSheet`, `FadioBarView`), `Fadio/Search/**`, `FadioFeatures/Today/**`, `FadioFeatures/Bar/**`, `DayEndpoints`, `InsightsEndpoints/Models`, `today.json`, `DemoServer+Today.swift` | le reste |
| **3 · Entraînement** | `Fadio/Workout/**` (dont `TrainingScreen`, séance en direct, capsule), `FadioFeatures/Workout/**`, API `Workout*`, `Exercise*`, `Routine*`, `Progression*`, `workout.json`, `DemoServer+Workout.swift`, `scripts/import-studio-gifs.py`, `Fadio/Resources/Exercises/` | le reste |
| **4 · Nutrition** | `Fadio/Nutrition/**` (dont `NutritionScreen`), `FadioFeatures/Nutrition/**`, API `Nutrition*`, `nutrition.json`, `DemoServer+Nutrition.swift` | le reste |
| **5 · Social** | `Fadio/Social/**` (dont `SocialScreen`, `SocialSheetView`), `Fadio/You/{FriendsFeedSection,FriendsView,CommentsView,NotificationsView}.swift`, `FadioFeatures/Social/**`, `FadioFeatures/You/{FeedModel,FriendsModel,CommentsModel,NotificationsModel,SocialTime}.swift`, API `Social*`, nouveau `social.json`, `DemoServer+Social.swift` | `YouComponents.swift` (il le lit sans le modifier ; un nouveau composant va dans `Fadio/Social/`) |
| **6 · Profil** | `Fadio/You/**` hors fichiers du lot 5 et hors `ShareWorkoutView.swift`, `Fadio/Settings/**`, `FadioFeatures/You/**` hors fichiers du lot 5 et hors `ShareWorkoutModel.swift`, `FadioFeatures/Settings/**`, API `Gamification*`, `Profile*`, `DataQuality*`, `Integrations*`, `ChatGPT*`, `Export*`, `Settings*`, `you.json`, `settings.json`, `DemoServer+Profile.swift` | — |
| **7 · Partage, surfaces, accueil** | `Fadio/You/ShareWorkoutView.swift`, `FadioFeatures/You/ShareWorkoutModel.swift`, `Fadio/Surfaces/**` (hors `SurfaceInbox` : signature stable), `FadioWidgets/**`, `FadioShared/**`, `Fadio/Onboarding/**`, `Fadio/Auth/**` (visuel seulement), `FadioFeatures/Surfaces/**` hors `DeepLink.swift`, `surfaces.json`, `core.json` (clés existantes inchangées), `DemoServer+Surfaces.swift` | — |

Règles de partage :
- **Fichiers d'un autre lot.** On ne modifie pas un fichier qui appartient à un autre lot. S'il faut un changement chez un voisin (une route, un composant, un lien profond), on le **demande dans le rapport final**, avec le code exact proposé.
- **Composants partagés.** Un nouveau composant générique va dans un **nouveau** fichier `Fadio/DesignSystem/<Nom>.swift`, préfixé par le lot (par exemple `TodayWidgetGrid.swift`). Les fichiers existants du design system ne se modifient pas.
- **Routes.** On peut ajouter des cas aux routes de son domaine (`TodaySheet`, `WorkoutSheet`, `NutritionSheet`, `SocialSheet`, `YouSheet`, `SettingsSheet`), en mettant à jour le `switch` de sa propre vue d'entrée.

## Rapport attendu de chaque lot

1. Les fichiers créés, modifiés ou supprimés.
2. Les écrans de la maquette réalisés, ceux qui restent et pourquoi.
3. Les écrans à capturer en CI : la route ou le lien profond souhaité, pour que l'intégrateur l'ajoute à `FadioScreenshotTests`.
4. Les changements demandés aux autres lots ou à l'intégrateur, avec le code exact.
5. Les API Swift dont la compilation est incertaine (pour une relecture ciblée).
6. Les besoins côté backend (routes manquantes).
