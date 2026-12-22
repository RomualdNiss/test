# FADIO — Phase 2 : direction artistique et design system

## 1. Trois directions réellement distinctes

Les trois sont visibles côte à côte dans le prototype (`index.html`, écran « Directions »).

### A — « Argile douce »
Le monde 3D de la mascotte appliqué à toute l'interface : fonds lavande, cartes très rondes (32 pt) à ombres douces colorées, dégradés pastel tricolores, mascotte sur presque chaque écran.
- **Pour** : identité immédiate, chaleureuse, très « FADIO », parle à un public grand public et débutant.
- **Contre** : se fatigue vite sur un usage quotidien, densité d'information faible, peut paraître enfantin aux pratiquants de musculation. Le risque « template mignon » est réel.

### B — « Précision éditoriale »
Fond blanc cassé, typographie forte (gros chiffres arrondis), données en vedette, couleurs du logo réservées aux métriques, mascotte rare et signifiante.
- **Pour** : qualité perçue au niveau de Bevel et Oura, lisibilité, densité maîtrisée, vieillit bien.
- **Contre** : seule, elle peut sembler froide et proche d'autres apps « premium santé ». La personnalité FADIO doit venir d'ailleurs.

### C — « Énergie sport »
Contrastes francs, en-têtes en dégradé violet → corail, cartes sombres même en thème clair, typographie condensée, très Strava/Hevy.
- **Pour** : motivant et sportif, parfait pour la séance et le social.
- **Contre** : agressif pour la nutrition et le suivi quotidien ; le dégradé omniprésent devient un effet artificiel ; mauvais pour un thème clair par défaut.

### Recommandation : **B, réchauffé par A, avec l'énergie de C dosée en séance**
- **La base est B** : blanc cassé légèrement teinté, données héros, beaucoup d'air.
- **Ce qu'on prend à A** : les rayons généreux, les ombres teintées très légères, et la mascotte aux **moments clés** (salutation du jour, états vides, célébrations, conseil, repos, hydratation).
- **Ce qu'on prend à C** : le dégradé de marque, réservé à **trois endroits** : l'orbe FADIO, le widget héros de balance et le mode séance en direct.

## 2. Design system

### Couleurs : rôles
| Rôle | Clair | Sombre | Usage |
|---|---|---|---|
| `brand.violet` | `#7C5CFC` | `#9A80FF` | Actions, énergie, sélection, orbe, lipides |
| `brand.coral` | `#FF6F61` | `#FF8A7E` | Effort, protéines, records, séance |
| `brand.blue` | `#2BA4F7` | `#5BBBFA` | Hydratation, glucides, pas |
| `brand.amber` (complément) | `#FFB547` | `#FFC56E` | Séries 🔥, badges (jamais une macro) |
| `state.success` | `#1FB57A` | `#3FD19E` | Objectif atteint (un état, jamais une action) |
| `text.violet` / `text.coral` / `text.blue` | `#5B3FD9` / `#C2453B` / `#0B6FB3` | couleur `brand` sombre | Texte coloré sur fond clair (≥ 4,5:1) |
| `bg` | `#F6F5FB` | `#12121C` | Fond de l'app (teinte lavande, **jamais noir pur**) |
| `surface` | `#FFFFFF` | `#1C1C2B` | Cartes |
| `surface.raised` | `#FFFFFF` + ombre | `#25253A` | Feuilles, panneau d'actions |
| `surface.tint.*` | brand à 8 % | brand à 14 % | Fonds teintés de widgets de domaine |
| `ink` / `ink.2` / `ink.3` | `#17162B` / `#5C5A73` / `#9694AA` | `#F4F3FA` / `#ABA9C2` / `#76748C` | Texte principal, secondaire, tertiaire |
| `line` | `#17162B` à 7 % | `#FFFFFF` à 8 % | Séparateurs, contours |

**Règle de contraste** (vérifiée au script) :
- Tous les textes passent 4,5:1 en clair comme en sombre (`text.*` de 5,3 à 6,7:1 sur blanc, bouton 5,8:1).
- En éléments graphiques sur blanc, seul le violet vif dépasse 3:1 (4,4). Le corail (2,7), le bleu (2,7) et l'ambre (1,8) restent en dessous.
- La règle est donc la suivante : un anneau, une barre ou une jauge aux teintes vives porte **toujours sa valeur en texte** à côté (le graphique décore la donnée, il ne la porte pas seul). Quand un graphique doit se lire sans texte (icône d'état seule, contour d'un champ, interrupteur), on utilise la variante `text.*`.
- En sombre, toutes les teintes vives dépassent 3:1.

**Dégradé de marque** : `linear(135°, #7C5CFC → #FF6F61)`, plus une variante tricolore `#7C5CFC → #2BA4F7` pour l'eau. Il n'est autorisé que sur l'orbe, le widget héros et le mode séance. *Mise à jour du 22 décembre 2026, après les retours TestFlight : plus de dégradé sur la carte énergie (« anneau clair », voir `carte-energie.html`) ; le mode séance suit le thème. Puis, à la demande de l'utilisateur : plus aucun dégradé dans l'interface, les boutons principaux sont en violet uni `#7C5CFC` avec texte blanc. Seul le style « Dégradé » des images partagées, choisi par l'utilisateur, reste.*

### Typographie (SF Pro Rounded, Dynamic Type)
| Token | Style iOS | Taille / graisse | Usage |
|---|---|---|---|
| `display` | `.largeTitle` | 34 / bold, chiffres tabulaires | Chiffre héros (kcal restantes) |
| `title` | `.title2` | 22 / bold | Titres d'écran compacts |
| `headline` | `.headline` | 17 / semibold | Titres de carte |
| `metric` | `.title3` | 20 / bold, tabulaires | Chiffres de widgets |
| `body` | `.body` | 17 / regular | Texte |
| `label` | `.subheadline` | 15 / medium | Libellés |
| `caption` | `.caption` | 12 / semibold, capitales espacées | Surtitres de widgets |

### Espacements, rayons, élévation
- **Grille 4 pt** : 4, 8, 12, 16, 20, 24, 32. Marge d'écran 16 pt (20 pt sur Pro Max). Écart entre widgets : 12 pt.
- **Rayons** : 12 (puces, petits contrôles), 20 (widgets), 28 (widget héros, feuilles, panneau), capsule (boutons, barre).
- **Élévation** : niveau 0 (à plat, fond `surface`) ; niveau 1 (`0 1 2 rgba(23,22,43,.04), 0 6 16 rgba(23,22,43,.05)`) pour les widgets ; niveau 2 (`0 12 32 rgba(60,40,160,.16)`) pour le panneau, l'orbe et les toasts. En sombre, on ne met pas d'ombre : l'élévation passe par une surface plus claire.

### Iconographie
SF Symbols en graisse `.semibold`, mode hiérarchique, dans une pastille ronde teintée (`surface.tint`) de 32 pt pour les widgets. Une icône = un domaine : `flame` énergie, `fork.knife` repas, `drop` eau, `figure.walk` pas, `scalemass` poids, `dumbbell` séance, `bed` récupération.

### Mouvement et haptique
- **Ressorts** : `.snappy` (0,25 s) pour les états, `.smooth` (0,4 s) pour les panneaux, `.bouncy` uniquement pour l'orbe et les célébrations.
- **Progression** : les anneaux et les jauges se remplissent en 0,8 s à l'apparition, une seule fois par session. Avec « Réduire les animations », l'état final est montré directement.
- **Haptique** : `.selection` (cran du radial, changement de jour), `.impact(.light)` (ajout rapide), `.success` (objectif atteint, anneau fermé), `.warning` (annulation).
- **Barre** : se réduit au défilement vers le bas, réapparaît dès qu'on remonte (natif iOS 26).

### Mascotte : usage par pose
| Pose | Où | Quand |
|---|---|---|
| Hello | En-tête d'Aujourd'hui | Premier lancement du jour, avant 11 h |
| Let's go | Carte Maintenant « séance prévue », mode séance | Séance à l'heure |
| Keep going | Carte Maintenant, widget objectif | Objectif à plus de 70 % |
| Hydrate | Widget eau | En retard sur l'eau |
| Celebrate | Plein écran célébration, bilan de séance | Record, badge, objectif atteint |
| Insights | Bilan de semaine, détail balance | Lundi, analyse |
| Tip | Astuces contextuelles, états vides | Découverte d'une fonction |
| Rest | Jour de repos, nuit, hors ligne | Après 22 h, jour off |

**Règles** : une seule mascotte visible à l'écran, jamais en arrière-plan décoratif, toujours à une taille ≤ 96 pt dans les écrans de données. Pas de mascotte dans les listes.

**Poses à créer** (brief illustrateur, même style 3D argile) : *course à pied* (existe en scène, à détourer proprement), *défi / duel* (deux poings), *hors ligne* (nuage barré), *chargement* (qui jongle avec des haltères, en boucle courte), *nutrition équilibrée* (assiette), *réflexion / balance* (tient une balance).
