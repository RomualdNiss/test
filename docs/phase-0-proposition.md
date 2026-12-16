# Fadio — Phase 0 : proposition

> App iOS native (SwiftUI, iOS 17+) sur l'API FitTrack `/api/v2`. Document à valider avant toute ligne de code.
> Rédigé le 16/12/2026. Domaine testé : `fit-track-eight-iota.vercel.app` (`/api/v2/health` répond, `/users/me` sans jeton rend 401).

**Le parti pris en une phrase :** Fadio est une app « du jour ». On l'ouvre pour voir où on en est et pour noter une chose en un geste, puis on la referme. Tout ce qui sert à configurer (programmes, plan, réglages) passe au second plan. La séance en direct et l'écran verrouillé sont les deux surfaces les plus soignées.

---

## 1. Les tâches clés et les taps visés

On compte les taps depuis l'app ouverte sur l'onglet Aujourd'hui. Les colonnes « Hors app » comptent depuis l'écran verrouillé, un widget ou Siri.

| # | Tâche | Fréquence | Chemin dans l'app | Taps (app) | Hors app |
|---|---|---|---|---|---|
| 1 | **Valider une série** pré-remplie | ~20 par séance | Séance en direct → « Valider » | **1** | **1** (bouton de la Live Activity) |
| 2 | Corriger le poids ou les reps avant de valider | ~1 série sur 3 | Boutons − / + (pas de clavier) | 1 par cran | — |
| 3 | **Démarrer la séance du jour** | 3 à 5 par semaine | Carte « Séance du jour » → « Commencer » | **1** | 0 (Siri, bouton Action), 1 (widget) |
| 4 | **Ajouter de l'eau** | 4 à 8 par jour | Tuile Eau → « +250 » | **1** | 1 (widget interactif, Centre de contrôle), 0 (Siri) |
| 5 | **Logger un aliment récent** | 3 à 5 par jour | « + Repas » (le moment du repas est deviné à l'heure) → « + » sur l'aliment | **2** | 2 (action rapide de l'icône) |
| 6 | Scanner un code-barres | 1 à 3 par jour | « + Repas » → Scanner → (scan) → « Ajouter » | **3** | 2 (action rapide « Scanner ») |
| 7 | Pesée | 1 par jour | Automatique par Santé ; sinon tuile Poids → valeur pré-remplie, ± 0,1 → « OK » | **0** / 2 à 3 | 0 (Siri : « je pèse 81,4 ») |
| 8 | Check-in récupération du matin | 1 par jour | Sommeil, HRV et FC de repos viennent de Santé ; carte « Comment tu te sens ? » : courbatures + humeur | **2** | — |
| — | Voir où j'en suis | n fois par jour | Ouvrir l'app | 0 | 0 (widget, écran verrouillé) |

**Règles qui rendent ces chiffres tenables :**
- **Ajout optimiste + « Annuler »** plutôt qu'une confirmation : on n'a pas de « Tu es sûr ? » sur les gestes fréquents, mais un toast « Annuler » pendant 5 s.
- **Tout est pré-rempli** : la série reprend la dernière fois, l'aliment sa dernière portion, la pesée la dernière valeur, le moment de repas l'heure.
- **Aucun clavier en séance.** Les pas d'incrément sont réglables par exercice (2,5 kg, 1 kg, 1 rep). Un tap sur la valeur ouvre un pavé numérique si besoin.

---

## 2. Architecture

### Les onglets : 4, et pas d'onglet Nutrition

| Onglet | Rôle | Source principale |
|---|---|---|
| **Aujourd'hui** | La journée : énergie et macros, séance prévue, repas, eau, pas, poids, sommeil, forme. On glisse horizontalement pour changer de jour, ce qui fait de cet écran le journal. | `GET /days/:date`, `/nutrition/meals?date=` |
| **Entraînement** | La semaine, la séance du jour, les programmes, l'historique et le catalogue d'exercices. | `/workouts/*` |
| **Progrès** | Le corps et la motivation : courbe de poids, score de forme, records, bilans IA, niveau, badges. | `/entries`, `/workouts/prs`, `/insights`, `/gamification/*` |
| **Amis** | Le fil, les notifications et le classement. | `/social/*` |

Le **profil et les réglages** sont derrière l'avatar en haut à droite, comme dans l'App Store ou Forme : on y va rarement, donc pas d'onglet pour eux.

**Je défends deux choix qui contredisent probablement le web :**
1. **Pas d'onglet Nutrition.** Un repas appartient à une journée : il vit dans Aujourd'hui. Logger un repas passe par une **feuille** qu'on ouvre de partout : Aujourd'hui, l'action rapide de l'icône, un widget ou Siri. On ne « va » pas dans une section pour manger. Les recettes et mes aliments sont des filtres de cette feuille. Bilan : un onglet de moins, et chaque onglet tient sa promesse.
2. **Pas de bouton « + » central dans la barre d'onglets.** Les règles d'Apple réservent la barre d'onglets à la navigation, et un « + » générique ajoute un tap de choix (« quoi ? »). Chaque tuile porte plutôt sa propre action : « +250 » sur l'eau, « + Ajouter » sur le dîner, « Commencer » sur la séance.

### Écrans et présentation

**Plein écran**
- Séance en direct. Elle se **réduit en capsule** au-dessus de la barre d'onglets, comme le mini-lecteur de Musique : on peut aller vérifier un repas sans quitter la séance.
- Scanner de code-barres (caméra).
- Onboarding.
- Célébration d'un record ou d'un badge (surcouche avec FADIO).

**Feuilles (avec leur hauteur)**
- Ajouter au repas : grande.
- Portion d'un aliment : moyenne.
- Eau, quantité libre : petite.
- Pesée : moyenne.
- Check-in récupération : moyenne.
- Choisir un exercice : grande.
- Progression d'un exercice, depuis la séance : moyenne, puis grande.
- Commentaires : grande.
- Profil et réglages : grande, avec sa propre pile de navigation.
- Partager une séance : moyenne.

**Navigation empilée**
- Détail d'un jour passé.
- Séance passée.
- Programme → jour → exercice et ses cibles.
- Catalogue d'exercices → progression et records.
- Poids et mensurations.
- Score de forme.
- Bilan IA.
- Badges.
- Profil d'un ami.
- Publication.
- Sous-pages des réglages : Mon plan, Données et vie privée, Intégrations, Unités, Langue.

---

## 3. Carte de navigation

```mermaid
flowchart TD
  Launch[Lancement] --> HasSession{Session au trousseau ?}
  HasSession -- non --> Welcome["Bienvenue (FADIO)"] --> Login["Connexion : Apple / e-mail"] --> Onb
  HasSession -- oui --> Onb{"onboarding/status"}
  Onb -- incomplet --> Body["Ton corps (champs manquants seulement)"] --> Goal["Ton objectif + rythme (aperçu en direct)"] --> Plan["Ton plan"] --> Perms["Santé, puis notifications"] --> Tabs
  Onb -- complet --> Tabs

  subgraph Tabs[Onglets]
    Today["Aujourd'hui"]
    Train[Entraînement]
    Progress[Progrès]
    Friends[Amis]
  end

  Today -. feuille .-> Meal[Ajouter au repas]
  Meal -. plein écran .-> Scan[Scanner]
  Meal -. feuille .-> Portion[Portion]
  Meal --> Describe["Décrire à FADIO (IA)"]
  Today -. feuille .-> Water[Eau]
  Today -. feuille .-> Weigh[Pesée]
  Today -. feuille .-> Recovery[Check-in récup]
  Today --> PastDay[Jour passé]
  Today -. plein écran .-> Live[Séance en direct]
  Train -. plein écran .-> Live
  Live -. feuille .-> Picker[Choisir un exercice]
  Live -. feuille .-> ExProg[Progression exo]
  Live --> Recap["Bilan de séance + records"] -. feuille .-> Share[Partager au fil]

  Train --> Routines[Programmes] --> RDay[Jour] --> REx[Exercice : cibles]
  Train --> History[Historique] --> SessionDetail[Séance passée]
  Train --> Catalog[Exercices] --> ExDetail[Progression + records]

  Progress --> Weight[Poids & mensurations]
  Progress --> Form[Score de forme]
  Progress --> Insights[Bilans IA]
  Progress --> Badges[Niveau & badges]
  Progress --> PRs[Records] --> ExDetail

  Friends --> Post[Publication] -. feuille .-> Comments[Commentaires]
  Friends --> Friend[Profil ami]
  Friends --> Notifs[Notifications]

  Avatar((Avatar)) -. feuille .-> Settings[Profil & réglages]
  Settings --> MyPlan[Mon plan]
  Settings --> Integrations["Santé, Garmin"]
  Settings --> Privacy[Données & vie privée]
  Privacy --> Export[Exporter]
  Privacy --> Delete[Supprimer le compte]
```

---

## 4. Raccourcis et surfaces iOS

Dans l'ordre où je les ferais :

| Ordre | Surface | Ce qu'elle apporte | Détails |
|---|---|---|---|
| **1** | **Live Activity + Dynamic Island** (repos, séance en cours) | Le moment critique se joue sans déverrouiller : le téléphone reste sur le banc, écran verrouillé, et le bouton « Série faite » valide en 1 tap. | Le décompte utilise `Text(timerInterval:)` : aucune mise à jour à pousser. Les boutons interactifs (« Série faite », « +30 s », « Passer ») sont des `LiveActivityIntent` qui écrivent dans la file locale partagée (App Group). En plus : une notification locale et un retour haptique en fin de repos. Mise à jour locale uniquement, pas besoin d'APNs. |
| **2** | **HealthKit** (lecture, puis écriture) | Supprime trois saisies par jour : pas, poids, sommeil. HRV et FC de repos nourrissent le score de forme. On écrit aussi la séance terminée (`HKWorkout`), pour que les anneaux d'Activité suivent. | Lecture en arrière-plan (`HKObserverQuery` et livraison en arrière-plan), puis envoi par lot à `POST /integrations/apple-health/ingest`. **Voir le risque R1 :** cette route attend le jeton du pont, pas le JWT. |
| **3** | **App Intents** (Siri, Raccourcis, bouton Action, Spotlight) | Le geste sans regarder : « Dis Siri, ajoute 250 ml d'eau dans Fadio », « commence ma séance du jour », « je pèse 81,4 », « combien il me reste de calories ? ». | Ce sont les mêmes intents que ceux des widgets et de la Live Activity : un seul code pour quatre surfaces. `AppShortcutsProvider` avec des phrases en français et en anglais. |
| **4** | **Widgets** (accueil et écran verrouillé) | Voir où on en est en 0 tap, agir en 1 tap. | **Petit :** anneau des kcal restantes + eau. **Moyen :** kcal et macros + boutons interactifs « +250 ml » et « Commencer Push ». **Verrouillé :** circulaire (kcal restantes), rectangulaire (prochaine séance ou macros), en ligne (pas). Les données viennent du cache App Group de `/days/today` ; on recharge la timeline après chaque écriture. |
| **5** | **Actions rapides de l'icône** | 2 taps vers le scan ou le repas. | Statiques : Scanner un aliment, Ajouter un repas, +250 ml d'eau, Peser. Dynamique : « Reprendre la séance » quand une séance est en cours. |
| **6** | **Centre de contrôle** | 1 tap pour l'eau et la séance, depuis n'importe où. | `ControlWidget` n'existe qu'**à partir d'iOS 18** : on le sert sous `@available(iOS 18, *)`, et iOS 17 s'en passe. Les intents sont déjà écrits à l'étape 3, donc le coût est faible. |
| Futur | **Apple Watch** | La FC réelle pendant la séance, et valider une série au poignet. | `HKWorkoutSession` sur la montre, avec la séance reflétée sur l'iPhone (iOS 17). La file d'écritures et les intents de l'étape 3 seront réutilisés tels quels. |

---

## 5. Maquettes des 5 écrans principaux

### 5.1 Aujourd'hui

```
┌──────────────────────────────────────────┐
│  ‹  Mardi 16 déc.  ›                (AL) │  glisser = jour précédent / suivant
│                                          │
│        ╭──────────────╮   Forme  82      │
│        │     530      │   ta normale     │
│        │kcal restantes│   75–85  ✓       │
│        ╰──────────────╯                  │
│   +130 kcal gagnées par ton activité     │  kcalInAdaptiveBonus
│   P ███████░ 142/165   G █████░░ 190/262 │
│   L ██████░░  58/75                      │
│                                          │
│ ┌ Séance du jour ──────────────────────┐ │
│ │ Push · 6 exos · ~65 min              │ │
│ │                        [▶ Commencer] │ │
│ └──────────────────────────────────────┘ │
│ ┌ Repas ───────────────────────────────┐ │
│ │ Petit-déjeuner             420 kcal  │ │
│ │ Déjeuner                   780 kcal  │ │
│ │ Dîner                    [+ Ajouter] │ │
│ └──────────────────────────────────────┘ │
│ ┌ Eau ───────────┐ ┌ Pas ──────────────┐ │
│ │ 1,75 / 2,5 L   │ │ 9 400 / 9 000  ✓  │ │
│ │ ██████░ [+250] │ │ via Santé         │ │
│ └────────────────┘ └───────────────────┘ │
│ ┌ Poids ─────────┐ ┌ Nuit ─────────────┐ │
│ │ 81,4 kg        │ │ 7 h 30            │ │
│ │ −0,3 kg / 7 j  │ │ HRV 62 · FC 54    │ │
│ └────────────────┘ └───────────────────┘ │
├──────────────────────────────────────────┤
│ Aujourd'hui  Entraînement  Progrès  Amis │
└──────────────────────────────────────────┘
```

- L'ordre des cartes suit l'heure : le matin, le check-in récup passe en tête ; le soir, le dîner.
- Une journée sans entrée (`hasEntry: false`) montre ses objectifs, et FADIO en état vide.

### 5.2 Séance en direct

```
┌──────────────────────────────────────────┐
│ ⌄   Push · 21:04         ⏸    Terminer   │  ⌄ = réduire en capsule
│ ● ● ◉ ○ ○ ○                  exo 3 sur 6 │  glisser ↔ entre exercices
│                                          │
│ Développé couché             [A1] ⓘ      │  A1 = superset, ⓘ = progression
│ La dernière fois : 80 × 8 · 8 · 7        │
│                                          │
│  1   80 kg × 8   RPE 8              ✓    │
│  2   80 kg × 8                      ✓    │
│ ▶3  ┌─────────────┐ ┌─────────────┐      │
│     │ −  80 kg  + │ │ −  8 reps + │      │  cibles ≥ 56 pt
│     └─────────────┘ └─────────────┘      │
│  4   80 kg × 8                      ·    │
│  + Série                                 │
│                                          │
│ ┌──────────────────────────────────────┐ │
│ │       ✓  Valider la série 3          │ │  72 pt, sous le pouce
│ └──────────────────────────────────────┘ │
└──────────────────────────────────────────┘

        Après « Valider » (le repos démarre seul) :
┌──────────────────────────────────────────┐
│              ╭───────╮                   │
│              │ 1:47  │  Repos            │
│              ╰───────╯                   │
│      [−15 s]   [+30 s]   [Passer]        │
│  Ensuite : B1 Écarté poulie · 15 kg × 12 │  superset : pas de repos entre A1 et B1
└──────────────────────────────────────────┘
```

- Écran toujours allumé, en option.
- Pas d'appui long ni de geste fin comme action principale : avec des doigts moites, le tap est le seul geste fiable.
- Vibration à 10 s de la fin du repos, puis en fin de repos.

### 5.3 Ajouter au repas (feuille)

```
┌──────────────────────────────────────────┐
│ Ajouter au  Dîner ▾                 OK   │  moment deviné à l'heure
│ ┌───────────────────────────────┐ [▣]   │  ▣ = scanner
│ │ 🔍 Chercher parmi 10 800 aliments │    │
│ └───────────────────────────────┘        │
│ (Récents) (Fréquents) (Recettes) (✦ Décrire) │
│                                          │
│ Skyr nature · 1 pot (150 g)   93 kcal (+)│  (+) = ajout direct, portion habituelle
│ Poulet grillé · 120 g        198 kcal (+)│  tap sur la ligne = feuille Portion
│ Riz basmati cuit · 150 g     195 kcal (+)│
│ Huile d'olive · 1 c. à s.     90 kcal (+)│
│ …                                        │
│──────────────────────────────────────────│
│ Ce dîner : 3 aliments · 486 kcal · P 52  │  ↶ Annuler le dernier
└──────────────────────────────────────────┘
```

- « ✦ Décrire » accepte la dictée, le texte ou une photo, et renvoie une liste modifiable avant « Tout ajouter ».
- La feuille **reste ouverte** entre deux ajouts : un repas compte plusieurs aliments.

### 5.4 Entraînement

```
┌──────────────────────────────────────────┐
│ Entraînement                    (+)  (AL)│
│ Cette semaine  L  M  M  J  V  S  D       │
│                ✓  ·  ✓  ◉  ·  ·  ·  3/4  │
│ ┌ Aujourd'hui · PPL, jour Push ────────┐ │
│ │ 6 exercices · dernière fois il y a 5 j│ │
│ │ [▶ Commencer]        [Séance libre]  │ │
│ └──────────────────────────────────────┘ │
│ Programmes                        Tout › │
│  ┌ PPL · 3 jours ┐ ┌ Haut/Bas · 4 j ┐    │
│ Historique                        Tout › │
│  Lun 15 · Legs · 58 min · 380 kcal · 🏆1 │
│  Sam 13 · Pull · 61 min · 410 kcal       │
│ Exercices et progression             ›   │
└──────────────────────────────────────────┘
```

### 5.5 Progrès

```
┌──────────────────────────────────────────┐
│ Progrès                [30 j | 90 j | 1 an]│
│ Poids  81,4 kg  →  76 kg  · vers le 1 mars│
│   ╲__╱╲___ courbe + moyenne lissée ___   │
│ Forme 82 · ta normale 75–85              │
│   sommeil ▲   HRV ▼   courbatures =      │
│ ┌ Ton bilan de la semaine · FADIO ✦ ─ › ┐│
│ Records récents                       ›  │
│   Squat 120 × 5  🏆   Tractions +10 × 6 🏆│
│ Niveau 12 · 340 XP · série de 9 j 🔥     │
│ Badges ›          Objectifs de perf ›    │
└──────────────────────────────────────────┘
```

---

## 6. Identité iOS proposée

**Couleurs**
- Je pose des **jetons sémantiques** dans l'Asset Catalog, chacun avec quatre variantes : clair, sombre, et clair et sombre en contraste élevé.
- Contrastes calculés (WCAG) sur le fond et la surface :

| Jeton | Clair | Sombre (proposé) | Contraste clair / sombre |
|---|---|---|---|
| `accent` (tout ce qui se touche) | `#6D51C8` | `#9F82FF` | 4,9 / 6,5 |
| `sky` (secondaire, glucides) | `#196D95` | `#5CC3F5` | 4,8 / 9,6 |
| `coral` (accent, lipides, alertes douces) | `#A64C30` | `#FF9A8C` | 4,8 / 9,3 |
| `success` (ÉTAT seulement) | `#047454` | `#3FD19E` | 4,9 / 9,8 |
| `background` / `surface` | `#ECEBF3` / `#F9F8FC` | `#0F0F16` / `#1C1B26` | — |
| `ink` (texte) | `#2C314C` | `#ECEBF3` | 10,8 / 16,1 |

- **Bouton plein :** blanc sur `#6D51C8` (5,7:1) ; en sombre, encre `#0F0F16` sur `#9F82FF` (6,5:1).
- **Macros :** protéines en violet, glucides en bleu ciel, lipides en corail. Ce sont des couleurs de données, jamais des couleurs d'action. Chaque macro porte aussi sa lettre, pour ne pas dépendre de la couleur seule.
- **Le vert ne marque que des états.** Une jauge « atteinte » passe au vert avec une coche.
- Les couleurs vives du logo (`#8765F8`, `#29B1F2`, `#FE7C6D`) restent réservées à l'icône, à FADIO et aux célébrations.

**Typographie et mouvement**
- SF Pro Rounded (`.fontDesign(.rounded)`) sur les styles Dynamic Type, et chiffres à chasse fixe (`.monospacedDigit()`) pour les compteurs et les chronos.
- Retours haptiques à la validation d'une série, à un record et à la fin du repos.
- « Réduire les animations » remplace les confettis par un fondu.

**Mascotte**
- FADIO apparaît dans les états vides, l'onboarding, les célébrations et le bilan IA. Jamais sur un écran de travail comme la séance ou le repas.
- **J'ai besoin des images**, en PDF vectoriel ou en PNG @2x et @3x à fond transparent : elles n'étaient pas jointes au message.

---

## 7. Ordre des phases (ajusté)

**Phase 1 : socle.** Auth, client API, file hors ligne et onboarding, comme demandé.

**Ensuite, je propose un ordre légèrement différent du tien :**
1. **Aujourd'hui** (lecture) **+ eau.** L'eau est l'écriture la plus simple et elle est additive : c'est le meilleur test de bout en bout de la file hors ligne et de l'idempotence, avant d'y mettre des séances.
2. **Séance en direct + Live Activity.** Le moment critique, avec la Live Activity dès le départ : c'est elle qui fait la différence avec le web.
3. **Repas** : recherche, récents, scan, puis l'IA.
4. **HealthKit + pesée**, avec `goal-plan/refresh` après chaque pesée. HealthKit avant la pesée manuelle, puisqu'il la rend presque inutile.
5. **Historique et progression**, Progrès, widgets et App Intents.
6. **Social.**

---

## 8. Risques

| # | Risque | Effet | Ce que je propose |
|---|---|---|---|
| **R1** | `POST /integrations/apple-health/ingest` attend le **jeton du pont**, pas le JWT. Son format de corps n'est pas documenté ici. | HealthKit, l'étape 2, est bloqué ou bricolé. | Soit la route accepte aussi le JWT utilisateur (le mieux), soit l'app crée un jeton de pont (`POST …/bridge-token`) et le garde au trousseau. **Il me faut le schéma du corps.** |
| **R2** | **Pas d'APNs** : l'API ne fait que du Web Push (VAPID). | Pas de notifications sociales ni de rappels serveur sur iOS natif. | V1 : notifications **locales** seulement (fin de repos, rappels d'eau et de pesée). Les notifications sociales attendent un ajout côté backend. |
| **R3** | Le **score de forme** n'a pas de route visible. Les records ne sont recalculés qu'à `finish`. | On serait obligé de recalculer côté app, ce qui contredit la règle. | Dis-moi où vit le score. Pour les records : fête **provisoire** en séance, par comparaison au cache de `GET /workouts/prs`, puis confirmation au `finish`. Ou bien la réponse de `POST …/sets` signale-t-elle un record ? |
| **R4** | File hors ligne avec **dépendances d'identifiants** : un repas créé hors ligne, puis ses aliments qui ont besoin du `mealId` ; une séance, puis ses exercices et leurs séries. | Des écritures orphelines ou mal ordonnées. | Identifiants temporaires locaux, résolus au rejeu. Une séance commencée hors ligne part en bloc par `POST /workouts/sessions/commit`. Clé d'idempotence par geste, persistée avec l'opération. |
| **R5** | Les écritures **additives** (`quick-entry/log`) se doublent si on rejoue sans clé. Les écritures **absolues** (`PATCH entries`) peuvent rendre un 409. | De l'eau comptée deux fois ; une journée écrasée. | La clé d'idempotence est obligatoire dans le client. Un 409 recharge la journée et rejoue le geste par-dessus. `force` n'est jamais envoyé sans geste explicite. |
| **R6** | **Recherche d'aliments hors ligne** : aucune route ne livre le catalogue complet. | En sous-sol, on ne peut pas chercher un nouvel aliment. | Hors ligne, on garde les récents, les fréquents, mes aliments et recettes en cache, et la saisie libre. C'est suffisant pour moi, à valider pour toi. |
| **R7** | **Sign in with Apple + suppression du compte** : Apple exige de révoquer le jeton Apple à la suppression, et Supabase ne le fait pas seul. | Rejet en revue App Store. | Vérifier que `DELETE /account` appelle le point de révocation d'Apple, ou l'y ajouter. |
| **R8** | **Double comptage des pas** : HealthKit, saisie manuelle, pas de séance, et peut-être déjà un raccourci Apple Santé branché sur le web. | Des pas et des kcal gonflés. | Santé devient la source unique des pas quand elle est active. Il faut savoir si l'ingest déduplique, et quoi faire d'un pont déjà configuré. |
| **R9** | **Fuseau** : le profil est en `Europe/Paris` mais l'appareil peut voyager. | Une journée mal attribuée. | On utilise `GET /days/today` pour « aujourd'hui » ; si le fuseau de l'appareil diffère de celui du profil, une bannière propose de le mettre à jour. |
| **R10** | **Le domaine `*.vercel.app` est en dur dans un binaire publié.** | Changer de domaine casse les versions installées. | Un domaine à toi (`api.…`) avant la soumission ; l'URL vit dans un `.xcconfig`. |
| **R11** | Libellés venus du serveur (moments de repas, badges, erreurs) : dans quelle langue ? | Une app anglaise avec des badges en français. | Selon la réponse à Q7. |

---

## 9. Mes questions

1. **Domaine :** `fit-track-eight-iota.vercel.app` est-il bien la production, ou y aura-t-il un domaine dédié (R10) ? Peux-tu me donner l'URL Supabase, la clé `anon` et le compte de test, **en dehors** du dépôt ?
2. **Apple Santé (R1) :** l'ingest peut-il accepter le JWT de l'app ? Sinon, quel est le schéma du corps de `/integrations/apple-health/ingest`, et l'ingest déduplique-t-il ?
3. **Score de forme (R3) :** quelle route le rend ? Et les records en direct : la réponse d'une série signale-t-elle un record ?
4. **Notifications (R2) :** des notifications locales seulement en V1, ça te va ? Un ajout APNs côté backend est-il envisageable plus tard ?
5. **Sign in with Apple (R7) :** le fournisseur Apple est-il configuré dans Supabase, avec quel Services ID et quelle Team ID ? La révocation à la suppression est-elle gérée ?
6. **Analyse IA d'un repas :** quel est le format de `POST /nutrition/parse-meal` pour une photo (base64 dans le JSON ou multipart, taille maximale) ? La clé OpenAI se saisit-elle dans l'app, via `PATCH /users/me/private` ?
7. **Langue :** le serveur traduit-il ses libellés (moments de repas, badges, `message` d'erreur) selon `language` ou `Accept-Language` ?
8. **Pas d'onglet Nutrition et profil derrière l'avatar** (§2) : validés ?
9. **Ordre des phases** (§7) : Aujourd'hui + eau avant la séance en direct, ça te va ?
10. **Unités :** faut-il gérer l'impérial (lb, ft) dès la V1, ou métrique seulement pour le lancement français ?
11. **Mascotte :** peux-tu joindre les poses (haltère, course, pomme, hydratation, sieste, chrono, pouce levé) ? Pas besoin de nouvelles poses.
12. **Compte développeur :** l'équipe Apple est-elle prête (App Group, HealthKit, Sign in with Apple et Push activés sur `fr.pixelprestige.fadio`) ? Je ne peux pas compiler ni signer d'ici : je n'ai ni Xcode ni simulateur dans cet environnement, voir ci-dessous.

> **Contrainte d'exécution :** je travaille dans un conteneur Linux, sans Xcode ni simulateur. Je peux écrire tout le code Swift, les tests et le projet, mais **la compilation et l'essai se feront sur ton Mac**, à moins de brancher une CI macOS comme GitHub Actions. À décider avant la phase 1.
