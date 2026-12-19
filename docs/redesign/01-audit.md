# FADIO — Phase 1 : audit

> 18/12/2026. Périmètre : `Fadio-iOS` (branche `codex/fadio-testflight`) et FitTrack web (`Fadio-backend-reference`).
> Aucune ligne de Swift n'a été modifiée pour cet audit.

## 1. En une phrase

Le **moteur** de FADIO est solide : API tolérante, file hors ligne, routeur, Live Activity, widgets, App Intents, accessibilité et textes localisés. La **carrosserie**, elle, n'existe pas encore. L'interface est faite de `List`, de `Section` et de `ProgressView` système posés sur deux gris, sans hiérarchie, sans élévation, sans mascotte et sans couleur assumée. Le concept de départ (« une barre qui comprend tout » et « trois échelles de temps ») a en plus caché les deux grandes activités de l'app, s'entraîner et manger, derrière des feuilles.

---

## 2. Inventaire des fonctionnalités (rien ne doit disparaître)

| Domaine | Fonctionnalité | Où aujourd'hui | Taps actuels | Place proposée |
|---|---|---|---|---|
| **Saisie** | Barre Fadio : « 250 », « 81,4 », « skyr », « push », texte libre IA | Dock bas, sur les 3 onglets | 1 + saisie | Orbe FADIO → panneau, champ en tête |
| | Puces suggérées (eau, repas du moment, pesée, séance) | Sous la barre, en permanence | 1 | Panneau d'actions (contextuel) + appui long radial |
| | Annulation 4 s / 10 s VoiceOver | Bandeau au-dessus de la barre | 1 | Toast flottant au-dessus de la barre d'onglets |
| | Viseur unique (code-barres / assiette IA) | Bouton 📷 du dock | 1 | Panneau d'actions + onglet Nutrition |
| | Menu « + » (repas, eau, poids, récup, qualité, bilans) | Barre d'outils d'Aujourd'hui | 2 | **Supprimé, car doublon** : tout passe dans le panneau |
| **Aujourd'hui** | Carte Maintenant (9 règles : reprise, brouillon, pesée, repas, séance, eau, incohérence, bilan, tout est fait) | Haut d'Aujourd'hui | 1 | Conservée : bandeau « Maintenant » avec mascotte contextuelle |
| | Anneau énergie + macros + bonus adaptatif | Aujourd'hui | 0 | Widget héros « Balance énergétique » + détail |
| | Fil du jour (repas, eau, séance, pesée…) | Aujourd'hui | 0 | Section « Journal » d'Aujourd'hui (repliable) |
| | Navigation entre jours | Chevrons sous le titre | 1 | Bande de dates à glisser (semaine) |
| | Eau, poids, récupération (feuilles) | Menu « + », Maintenant | 2 | Widgets cliquables + panneau |
| | Brouillons ChatGPT, qualité des données, bilans | Menu « + », Maintenant | 2 | Maintenant + centre « Coach » dans Profil |
| | Célébrations (record, badge) | Plein écran | – | Conservées, avec mascotte Celebrate + confettis |
| **Semaine** | 7 jours, plan, programmes, bilan, mois | Onglet Semaine | 1 | Bascule **Jour / Semaine** dans Aujourd'hui ; programmes → Entraînement |
| **Nutrition** | Journal de repas, recherche, portions, récents | Feuille `logMeal` | 2 | **Onglet Nutrition** |
| | Modifier un repas, aliments perso, recettes | Feuilles | 3+ | Onglet Nutrition |
| | Analyse IA (photo / texte), clé OpenAI | Barre, Réglages | 2 | Inchangé |
| **Entraînement** | Séance en direct, repos, capsule, Live Activity | Plein écran + capsule | 1 | Inchangé, capsule en accessoire de la barre iOS 26 |
| | Programmes, routine, planification | Semaine › carte | 2–3 | **Onglet Entraînement** |
| | Catalogue d'exercices, progression e1RM, records | Feuilles | 3+ | Onglet Entraînement (records, progression) |
| | Historique, détail, bilan de fin | Toi › carte, feuille | 2–3 | Onglet Entraînement |
| **Social** | Fil (posts, séance partagée, réactions, commentaires, signaler, supprimer) | Aujourd'hui (3) + Toi | 1–2 | **Onglet Social** + rappel compact sur Aujourd'hui |
| | Amis, demandes, recherche, profil d'ami | Toi › feuille | 2 | Onglet Social |
| | Classement, notifications | Toi | 2 | Onglet Social (cloche en haut) |
| | Partager une séance | Bilan de fin | 1 | Bilan de fin + carte « Partager » |
| | Visibilité (`SocialVisibility`) | Réglages / partage | 3 | Écran « Confidentialité » dédié dans Social |
| **Toi** | Profil, niveau/XP, séries, poids, badges, objectifs | Onglet Toi | 1 | **Profil** (avatar en haut d'Aujourd'hui et de Social) |
| **Réglages** | Plan d'objectif, profil, préférences, Santé, clé OpenAI, synchro, données, suppression | Toi › ⚙︎ | 2 | Profil › Réglages (inchangé, restylé) |
| **Surfaces** | Widgets accueil (moyen) et verrouillé, contrôles eau/séance, Siri, actions rapides, liens `fadiotest://` | Système | 0 | Restylés avec le nouveau design system ; nouveaux widgets « Balance » et « Pas » |

**Écarts avec FitTrack web** (fonctions présentes sur le web, absentes ou cachées sur iOS) :
jauge de forme et récupération (`recovery/ReadinessGauge`), charge d'entraînement (`TrainingLoadScreen`), courbes e1RM et frise des records (`E1rmTrendsCard`, `PrTimelineCard`), récap mensuel et partage (`recap/*`), photos de progression et mensurations (`measurements/*`), coach (`coach/CoachScreen`), visite guidée (`tutorial/*`), estimation et détail énergie (`EstimationScreen`, `EnergyDetailSheet`).
Les maquettes leur donnent une place. Leur mise en œuvre dépendra des routes API disponibles et sera vérifiée en phase 4.

> Le libellé « semaine de deload » vu chez un ami ne vient pas du code iOS ni du web : c'est un texte du serveur (nom de programme ou bilan) affiché tel quel. Le vrai problème est que la séance elle-même n'est pas mise en scène.

---

## 3. Problèmes classés

### Architecture et navigation (critique)
1. **Le chrome en bas mange environ 25 % de l'écran** (`MainShell.BottomDock`) : bandeau de synchro, capsule de séance, puces, champ texte de 44 pt, bouton photo, fond `.bar`, puis la barre d'onglets système. Sur un iPhone SE, il reste moins de 60 % de l'écran pour le contenu. Rien ne se replie au défilement.
2. **Les onglets décrivent le temps, pas les intentions.** Quelqu'un qui ouvre l'app pour « faire ma séance » ou « voir ce que j'ai mangé » ne sait pas qu'il faut aller dans Semaine ou passer par une feuille. Entraînement et Nutrition, cœur du produit, n'ont aucune porte d'entrée visible.
3. **Il y a deux façons d'ajouter** : la barre Fadio et le menu « + », qui ne proposent pas les mêmes choses.
4. **Le social est éparpillé** entre Aujourd'hui (3 posts) et Toi (cartes amis et classement). Il n'a donc pas de lieu, et on n'a aucune raison d'y revenir.
5. **Tout s'ouvre en feuille.** Programmes, historique, recettes et progression s'empilent dans des sheets avec leur propre pile de navigation, au lieu de vivre dans un onglet. On perd le contexte et le retour arrière.

### Visuel (critique)
6. **Il n'y a pas de design system** : 7 couleurs d'assets, des rayons de 12, 16, 18 et 20 selon les fichiers, des marges `padding()` par défaut, aucune ombre ni élévation, aucun token typographique.
7. **Les couleurs du logo sont éteintes.** Pour le contraste du texte, l'UI utilise `#6D51C8`, `#196D95` et `#A64C30`. C'est juste pour du texte, mais appliqué aussi aux anneaux, barres et icônes, cela donne une palette brune et terne. Les éléments graphiques n'ont besoin que de 3:1, et les teintes vives du logo y ont toute leur place.
8. **Il n'y a pas de hiérarchie** : `TodayCard`, `YouCard` et `StaleNotice` ont le même fond, le même poids et la même taille. L'anneau d'énergie n'a pas plus d'importance qu'une ligne de fil.
9. **Les composants système sont bruts** : `ProgressView` linéaires pour les macros, `.borderedProminent` pour les actions, `List` groupées pour les formulaires. Rien n'est signé FADIO.
10. **La mascotte est absente**, alors qu'on dispose de 8 poses et de 15 scènes de grande qualité. Les états vides sont de simples textes gris.
11. **Le sombre est presque noir** (`#0F0F16`) avec des surfaces `#1C1B26` : peu de profondeur, et un contraste trop dur.

### Fonctionnel / données
12. **Les données de l'API ne sont pas montrées** : dépense (`kcalOut`, `activeKcal`, `tef`, `totalOut`), balance, pas, hydratation, poids du jour, sommeil, HRV et FC de repos sont dans `DayModels` mais absents d'Aujourd'hui.
13. **La balance énergétique est illisible** : l'anneau montre « restant » sans dire d'où vient la dépense (métabolisme de base + activité + digestion).
14. **La séance partagée est un badge** de 5 chiffres, sans exercices, sans mise en avant du record et sans visuel.
15. **Le classement** se limite à une phrase « teaser » ; il n'y a pas de défi.
16. **Course à pied** : `SharedWorkoutSummary` n'a ni distance, ni allure, ni tracé. C'est un **besoin API** à porter côté serveur.

### Ressenti
17. Il n'y a pas de skeletons : on voit `ProgressView()` au centre, puis un saut de mise en page.
18. Les micro-interactions sont rares : un seul `sensoryFeedback(.success)` sur la barre, aucune animation de progression d'anneau, aucun retour sur un ajout d'eau.
19. Les transitions sont celles du système (push, sheet), sans continuité entre une carte et son détail (pas de `matchedTransitionSource` / zoom iOS 18+).

---

## 4. Composants : garder, refondre, créer

| Garder tel quel (logique) | Refondre (vue) | Créer |
|---|---|---|
| `FadioBarModel`, `BarParser`, `BarSuggestions` | `FadioBarView` → panneau d'actions | `DesignSystem/` : tokens, `FadioCard` (variantes héros / widget / liste), `MetricRing`, `MacroRings`, `Gauge`, `Sparkline`, `WaterGlass`, `StatTile`, `Skeleton`, `MascotView`, `FadioButtonStyle`, `Chip`, `Toast` |
| `NowRules`, `TodayModel`, `WeekModel` | `NowCard`, `EnergyRingCard`, `DayFeedSection`, `WeekTabView` | `DashboardLayout` (widgets ordonnables, persistés) |
| `LiveWorkoutModel/State/Store` | `LiveWorkoutCapsule` (accessoire iOS 26) | `QuickActionOrb` + menu radial |
| `FeedModel`, `CommentsModel`, `FriendsModel` | `YouPostCard`, `YouSharedWorkoutBadge` | `WorkoutPostCard`, `RunPostCard`, `ChallengeCard`, `PrivacyView` |
| `AppRouter` (on ajoute des `AppTab`) | `MainShell` | `TrainingScreen`, `NutritionScreen`, `SocialScreen`, `ProfileScreen` |
| `StateViews` (les 4 états) | Restylés avec la mascotte | Skeletons par widget |
| Widgets, Live Activity, contrôles | Restylés | Widget « Balance », widget « Pas » |

---

## 5. Architecture proposée

```
╭ Aujourd'hui · Entraînement · Nutrition · Social ╮  (◉)   barre Liquid Glass + orbe FADIO détaché à droite
╰─────────────────────────────────────────────────╯        au défilement : (⌂) [ Push 24:10 ] (◉)
```

- **Aujourd'hui** : le tableau de bord personnel. Bascule **Jour / Semaine** en haut (Semaine reprend l'onglet actuel : 7 jours, plan, bilan, mois). L'avatar en haut à droite ouvre **Profil** (Toi + Réglages).
- **Entraînement** : séance du jour, « Démarrer », programme de la semaine, historique, records et progression, catalogue.
- **◉ Orbe FADIO** (bouton détaché à droite de la barre, comme la recherche dans iOS 26, pas un onglet). Un orbe central a été écarté, parce qu'il n'est pas natif et empêche la réduction de la barre : **tap** = panneau compact avec la barre Fadio en tête et des actions contextuelles ; **appui long** = menu radial à 4 gestes (eau, repas, poids, photo) avec haptique à chaque cran.
- **Nutrition** : journal du jour par repas, macros, recettes, aliments perso, viseur.
- **Social** : fil, défis, classement, amis, notifications et confidentialité.
- **Accessoire flottant** (iOS 26 `tabViewBottomAccessory`) : la séance en cours et l'état de synchro, seulement quand ils existent.

**Pourquoi abandonner les « trois échelles de temps »** : elles étaient élégantes sur le papier, mais elles obligent à traduire une intention (« je m'entraîne ») en échelle (« c'est la semaine »). Les meilleures apps du marché (Hevy, Lifesum, Apple Fitness) nomment les activités. Le temps reste présent, sous forme de bascule Jour / Semaine dans Aujourd'hui et de tendances dans chaque domaine.

**Alternative montrée dans les maquettes** : garder Aujourd'hui · Semaine · Toi et ajouter Social. C'est moins de rupture, mais Entraînement et Nutrition restent cachés.
