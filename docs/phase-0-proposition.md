# Fadio — Phase 0 : proposition (v2, regard neuf)

> Rédigée le 17/12/2026. La v1 reste dans l'historique git.
>
> **Ce que j'ai volontairement mis de côté pour cette version :** le catalogue de l'API, la liste des fonctions du web et sa découpe en sections. La v1 en découlait trop : ses onglets suivaient les familles de routes.
> **Ce que je garde :** la promesse (une seule app pour sa forme), les deux moments critiques (la série, le repas), la marque, et les contraintes iOS.
> Je ne reviens vers l'API qu'à la toute fin, pour lister ce qui doit être vérifié.

---

## L'idée en trois phrases

1. **Fadio ne se consulte pas, il se répond.** Une personne n'ouvre pas une app de forme pour « naviguer », mais pour noter une chose ou savoir quoi faire maintenant.
2. **Une seule porte d'entrée pour noter : la barre Fadio.** Un champ en bas de l'écran, toujours là, qui comprend « 250 », « 81,4 », « skyr », « push », ou une photo. Plus besoin de choisir d'abord un menu « eau », « poids » ou « repas ».
3. **Le temps est l'organisation de l'app.** Il y a trois échelles, donc trois onglets : **Aujourd'hui** (agir), **Semaine** (tenir son plan), **Toi** (voir le long terme). Les objectifs de forme se jouent à la semaine : une journée est trop bruitée pour juger, un mois trop loin pour corriger.

---

## 1. Les tâches clés

| # | Tâche | Ce que fait la personne | Taps visés |
|---|---|---|---|
| 1 | **Valider une série** | « Fait », depuis l'app ou l'écran verrouillé | **1** |
| 2 | **Démarrer la séance prévue** | La carte « Maintenant » propose la séance à son heure → « Go » | **1** (0 avec Siri ou le bouton Action) |
| 3 | **Boire** | Puce 💧 sous la barre Fadio | **1** |
| 4 | **Refaire un repas habituel** | Carte « Comme hier ? » au bon moment → « Oui » | **1** |
| 5 | **Logger un aliment** | Barre Fadio → taper 3 lettres → choisir | **2 + 3 lettres** |
| 6 | **Code-barres ou photo d'assiette** | Barre Fadio → 📷 → un seul viseur : le code-barres se lit seul, l'assiette se photographie | **2** |
| 7 | **Se peser** | Rien : Santé s'en charge. Sinon « 81,4 » dans la barre | **0** / 1 + saisie |
| 8 | **Savoir où j'en suis** | Ouvrir l'app, ou regarder l'écran verrouillé | **0** |

**Mes règles :**
- On n'a jamais à choisir une catégorie avant d'agir.
- Pas de confirmation sur un geste fréquent : on agit, puis on peut annuler.
- Ce que la personne refait souvent lui est proposé **avant** qu'elle le cherche.

---

## 2. Architecture

```
┌───────────────────────────────────────────┐
│                                           │
│        Onglet actif                       │
│        (Aujourd'hui / Semaine / Toi)      │
│                                           │
├───────────────────────────────────────────┤
│ ( Dis ou cherche…            📷  🎙 )     │  ← barre Fadio, sur les 3 onglets
│   💧+250   🍽 Repas   ⚖︎   ▶︎ Séance       │  ← puces qui changent avec l'heure
├───────────────────────────────────────────┤
│   Aujourd'hui      Semaine      Toi       │
└───────────────────────────────────────────┘
```

### Les trois onglets

**Aujourd'hui — « qu'est-ce que je fais maintenant ? »**
- **En haut, une seule carte, « Maintenant », qui suit l'heure.** Elle propose :
  - le matin : « Comment tu as dormi ? » (avec la nuit lue dans Santé) ;
  - au repas : « Comme hier ? » ;
  - à l'heure de la séance : « Push, on y va ? » ;
  - le soir : « Il te reste 30 g de protéines ».
- **Dessous, un anneau** : le budget du jour (énergie, avec les trois macros autour).
- **Puis le fil du jour**, du plus récent au plus ancien : repas, eau, séance, pesée, et ce que font tes amis.
- **Glisser horizontalement** fait changer de jour.

**Semaine — « est-ce que je tiens mon plan ? »**
- Les 7 jours en colonnes : séances prévues et faites, équilibre de chaque jour, et la tendance du poids sur la semaine.
- Le **bilan de FADIO** arrive ici chaque lundi.
- On **planifie** depuis cet écran : glisser un programme sur un jour.
- Les programmes et la bibliothèque d'exercices se trouvent sous cet onglet, parce qu'on prépare une séance à l'échelle d'une semaine.

**Toi — « est-ce que j'avance ? »**
- Le long terme : poids et mensurations, forme comparée à ta normale, records, progression par exercice, niveau et badges.
- Plus bas : tes amis et ton profil, puis l'objectif, les données, la vie privée et les réglages.

### Ce que je défends

- **Pas d'onglet Nutrition, Entraînement ou Social.** Ce sont des catégories de données, pas des moments de vie. On mange et on s'entraîne *aujourd'hui* : c'est dans le fil. On progresse *dans le temps* : c'est dans Toi.
- **Le social est dans le fil**, pas dans un onglet. Pour qui n'a pas encore d'amis, un onglet Social serait un écran vide permanent. Pour qui en a, voir la séance de Léa entre son déjeuner et sa propre séance motive davantage qu'un fil séparé. La liste d'amis, les demandes et le classement sont dans Toi.
- **La barre Fadio plutôt qu'un bouton « + »** : un « + » oblige à choisir dans une liste. La barre devine. Si le texte est ambigu (« 80 »), elle propose deux puces : « 80 kg » ou « 80 g de… ».
- **La séance est un mode, pas un écran.** Quand elle démarre, elle prend tout l'iPhone : plein écran, Live Activity, écran allumé. Elle se réduit en capsule si on veut vérifier autre chose.

### Ce qui comprend la barre Fadio

| Saisie | Compris comme | Sans réseau ? |
|---|---|---|
| `250`, `50 cl`, `un verre` | Eau | Oui |
| `81,4` (entre 30 et 300) | Pesée, avec une puce « c'est autre chose » | Oui |
| `9400 pas` | Pas | Oui |
| `skyr`, `poulet` | Recherche d'aliments, puis portion | Récents oui, catalogue non |
| `push`, `jambes` | Démarrer la séance correspondante | Oui |
| `2 œufs et une tartine` | Analyse IA de la description | Non |
| 📷 | Code-barres lu seul, ou photo d'assiette envoyée à l'IA | Code-barres : seulement s'il est en cache |

Les règles simples (nombres, unités, mots connus) sont **analysées sur l'iPhone**, sans IA et sans réseau. L'IA ne sert qu'au texte libre, et reste facultative.

---

## 3. Carte de navigation

```mermaid
flowchart TD
  Start[Lancement] --> Onb{Compte prêt ?}
  Onb -- non --> O1["FADIO se présente"] --> O2["Connexion (Apple / e-mail)"] --> O3["4 questions : corps"] --> O4["Ton cap : perdre / maintenir / prendre"] --> O5["Ton plan, en clair"] --> O6["Santé ? (facultatif)"] --> Tabs
  Onb -- oui --> Tabs

  subgraph Tabs[" "]
    Today["Aujourd'hui"]
    Week[Semaine]
    You[Toi]
  end

  Bar(("Barre Fadio")) -. feuille .-> Result["Ce que j'ai compris → ajouter"]
  Bar -. plein écran .-> Cam["Viseur unique : code-barres / assiette"]
  Today --> Now["Carte Maintenant"]
  Now -. plein écran .-> Live["Mode séance"]
  Week -. plein écran .-> Live
  Live --> Done["Fin : records, FADIO, partager"]
  Today --> Item["Élément du fil (repas, séance…)"] -. feuille .-> Edit[Modifier / supprimer]
  Week --> Plan["Programmes & exercices"]
  Week --> Review["Bilan de la semaine"]
  You --> Trends["Poids, forme, records"]
  You --> Social["Amis, demandes, classement"]
  You --> Settings["Objectif, données, réglages"]
  Settings --> Delete["Supprimer mon compte"]
```

**Présentation :**
- **Plein écran :** le mode séance, le viseur, l'onboarding et les célébrations.
- **Feuilles :** le résultat de la barre, la modification d'un élément et le choix d'un exercice.
- **Le reste s'empile** dans l'onglet.

---

## 4. Surfaces iOS : dans l'ordre où je les ferais

1. **Live Activity + Dynamic Island**, pour la séance. C'est l'interface principale de la séance quand le téléphone est posé et verrouillé : la série à faire, le chrono de repos, et le bouton « Fait ».
2. **App Intents.** Les mêmes actions que la barre Fadio : boire, se peser, démarrer la séance, et « combien il me reste ? ». Un seul code sert Siri, Raccourcis, le bouton Action, Spotlight, les widgets interactifs, la Live Activity et, plus tard, la montre.
3. **HealthKit**, en lecture : pas, poids, sommeil, HRV, FC de repos. Trois saisies quotidiennes disparaissent. En écriture : la séance terminée.
4. **Widgets.**
   - **Verrouillé :** l'anneau du jour, et la prochaine séance.
   - **Accueil :** la carte « Maintenant » en widget, avec un bouton qui fait l'action proposée.
5. **Actions rapides de l'icône :** viseur, eau, « Reprendre la séance ».
6. **Centre de contrôle** (iOS 18 et plus) : eau, et démarrer la séance.
7. **Apple Watch**, plus tard : valider une série au poignet, et la vraie FC pendant la séance.

---

## 5. Maquettes

### Aujourd'hui

```
┌───────────────────────────────────────────┐
│ ‹ Mercredi 17 ›                       (A) │
│ ┌ Maintenant ───────────────────────────┐ │
│ │  12:41 · Comme hier ?                  │ │
│ │  Poulet, riz, brocolis · 640 kcal      │ │
│ │              [Non, autre]    [Oui ✓]   │ │
│ └────────────────────────────────────────┘ │
│            ╭──────────────╮                │
│       P ●  │     1 240    │  ● G           │
│            │ kcal restantes│               │
│            ╰──────────────╯  ● L           │
│ ─ Fil ─────────────────────────────────── │
│ 10:15  💧 500 ml                          │
│ 08:02  🍽 Petit-déj · skyr, avoine  410   │
│ 07:30  😴 7 h 30 · forme 82 (ta normale)  │
│ hier   🏋 Léa a fini « Legs » · 🔥 ·  👏  │
├───────────────────────────────────────────┤
│ ( Dis ou cherche…              📷  🎙 )   │
│   💧+250   🍽 Déjeuner   ▶︎ Push 18:00      │
├───────────────────────────────────────────┤
│    Aujourd'hui      Semaine       Toi      │
└───────────────────────────────────────────┘
```

### Mode séance

Un seul geste par écran.

```
┌───────────────────────────────────────────┐
│ ⌄  Push · 24:10                 Terminer  │
│                                           │
│  Développé couché                3 / 4    │
│                                           │
│            80 kg  ×  8                    │  très gros, lisible à 1 m
│        [−] [+]       [−] [+]              │
│                                           │
│  La dernière fois : 80 × 8 · 8 · 7        │
│                                           │
│ ┌───────────────────────────────────────┐ │
│ │                 FAIT                  │ │  moitié basse de l'écran
│ └───────────────────────────────────────┘ │
└───────────────────────────────────────────┘
     ↓ « Fait » : l'écran entier devient le repos
┌───────────────────────────────────────────┐
│                 1:47                      │
│        [−15 s]  [+30 s]  [Passer]         │
│  Ensuite : Écarté poulie · 15 kg × 12     │
└───────────────────────────────────────────┘
```

- **Glisser vers le haut** affiche la séance entière : la liste, l'ajout ou le remplacement d'un exercice, les supersets.
- **Expérience à tester : le « mode banc ».** Quand l'iPhone est posé à plat, détecté par le capteur de mouvement, les chiffres grossissent encore et seul « Fait » reste visible.

### Viseur unique

```
┌───────────────────────────────────────────┐
│  ✕                               Dîner ▾  │
│  ┌─────────────────────────────────────┐  │
│  │                                     │  │
│  │   [ code-barres : lu tout seul ]    │  │
│  │   [ assiette : déclencheur ◯ ]      │  │
│  │                                     │  │
│  └─────────────────────────────────────┘  │
│  Récents :  Skyr (+)  Poulet (+)  Riz (+) │
└───────────────────────────────────────────┘
```

### Semaine

```
┌───────────────────────────────────────────┐
│ Semaine du 14 déc.        Plan : −0,5 kg  │
│   L    M    M    J    V    S    D         │
│  ✓🏋  ·   ◉🏋   ·   🏋?   ·    ·          │  🏋? = prévue, glisser pour déplacer
│  −420 −610 −180                            │  équilibre du jour
│ Poids : 81,9 → 81,4  (–0,5 ✓ dans le plan)│
│ ┌ FADIO · ton bilan de lundi ───────── › ┐│
│ Programmes ›          Exercices ›         │
└───────────────────────────────────────────┘
```

### Toi

```
┌───────────────────────────────────────────┐
│ (A) Alex · niveau 12 · série de 9 j 🔥    │
│ Poids  ╲__╱╲___   81,4 → 76 kg vers mars  │
│ Forme  82 · ta normale 75–85              │
│ Records  Squat 120×5 🏆 · Tractions +10 🏆│
│ Badges ›   Amis (4) ›   Classement ›      │
│ Mon objectif ›  Mes données ›  Réglages › │
└───────────────────────────────────────────┘
```

---

## 6. Identité

- **Couleurs**
  - **Le violet est réservé à ce qui se touche** : la barre, les boutons, la puce active.
  - **Le vert ne marque que des états.**
  - Les **couleurs vives du logo** vont à FADIO, à l'icône et aux célébrations.
  - **Mode sombre** dérivé, contrastes vérifiés (4,8:1 au minimum). Il y a le détail dans la v1, et je le reprends tel quel.
- **Typographie :** SF Pro Rounded sur les styles Dynamic Type, et chiffres à chasse fixe.
- **FADIO est la voix de la barre et de la carte « Maintenant »** : c'est lui qui « propose ». Il apparaît en entier seulement dans l'onboarding, les états vides et les célébrations.

---

## 7. Risques et questions

**Risques de concept**
1. **La barre Fadio peut se tromper.** Il faut un retour clair (« J'ai compris : 250 ml d'eau ») et une annulation immédiate. À tester tôt, avec de vraies saisies.
2. **La carte « Maintenant » peut agacer** si elle se trompe d'heure ou insiste. Elle apprend des refus : « Non » trois fois, et elle ne propose plus la même chose.
3. **Le social dans le fil** peut noyer ses propres données. Il faudra regrouper, par exemple « 3 amis se sont entraînés ».

**À vérifier côté API**, sans changer le concept :
- Apple Santé : quelle authentification et quel format d'envoi ?
- Le score de forme : où est-il calculé ?
- Les notifications natives : l'API ne fait que du Web Push.
- La révocation de Sign in with Apple à la suppression du compte.

**Mes questions**
1. Le concept **barre Fadio + trois échelles de temps** te parle-t-il, ou préfères-tu une structure plus classique ?
2. Le **social dans le fil** plutôt qu'en onglet : d'accord ?
3. Peux-tu m'envoyer **les images de la mascotte**, l'URL Supabase, la clé `anon` et un compte de test ?
4. Le **mode banc** (détection du téléphone posé) : à prototyper ou à oublier ?

---

## 8. Tests : ce qui est branché

La CI tourne sur GitHub Actions, dans `.github/workflows/ci.yml` :
- **`core` (Linux) :** compile et teste `FadioCore`, le cœur sans interface (dates, erreurs, et demain la file hors ligne et l'analyse de la barre). C'est rapide et peu coûteux.
- **`ios` (macOS) :** génère le projet Xcode avec XcodeGen, compile l'app et lance les tests sur un simulateur iPhone. La signature est désactivée.

Pour l'instant, l'app n'est qu'un **squelette neutre** : écran d'accueil, String Catalog fr/en, couleurs de la marque. Il sert à prouver la chaîne de compilation et de test. Aucun choix de la phase 0 n'y est figé.
