# FADIO — Benchmark : la meilleure idée de chacun, traduite pour FADIO

> Ne rien copier. Pour chaque app : ce qu'elle fait mieux que tout le monde, puis ce que FADIO en retient.

| App | Ce qu'elle fait de mieux | Ce que FADIO en fait |
|---|---|---|
| **Bevel** | Un tableau de bord de **widgets de tailles différentes**, très aéré, où chaque carte a un seul chiffre héros, un mini-graphique et une couleur de domaine. Ses jauges semi-circulaires sont élégantes. | Grille de widgets 2 colonnes (petit 1×1, large 2×1, héros 2×2). Un chiffre héros par widget, avec une couleur par domaine : violet énergie, corail effort, bleu eau. Mode édition. |
| **Apple Fitness** | Les **anneaux** comme langage, une continuité totale entre carte et détail, des animations à ressort et l'haptique au bon moment. | Anneaux de macros concentriques, transition zoom carte → détail (`matchedTransitionSource`), anneaux qui se remplissent à l'ouverture, haptique quand un anneau se ferme. |
| **Apple Santé** | La **hiérarchie** : un résumé épinglé, puis les catégories, et des graphiques J/S/M/6M/A identiques partout. | Bascule Jour / Semaine homogène ; même composant de graphique pour le poids, les pas et les calories. |
| **WHOOP** | Trois **scores** compris en une seconde (Strain, Recovery, Sleep) et un coach qui explique. | Plus tard : une jauge de forme (FitTrack web l'a déjà). Le « pourquoi » de chaque chiffre s'obtient au tap. |
| **Oura** | Le calme : beaucoup de blanc, une typographie éditoriale et des contributeurs listés sous chaque score. | Le détail de la balance liste ses contributeurs : métabolisme de base, activité, pas, digestion. |
| **Garmin Connect** | Un dashboard **personnalisable** carte par carte, très riche. | Ajout, retrait et réordonnancement des widgets, mais avec un jeu par défaut intelligent pour ne pas laisser un écran vide à configurer. |
| **Strava** | Une **carte d'activité** sociale qui rend l'effort désirable : tracé, 3 chiffres, kudos en 1 tap, segments et records mis en avant. | Cartes de séance et de course avec chiffres clés, record en badge corail et réaction en 1 tap. |
| **Hevy** | Le social **par la séance** : on voit les exercices, les séries et les records des amis, et on peut copier la routine. | Carte de séance dépliable (top 3 exercices + meilleures séries) et bouton « Faire cette séance ». |
| **Lifesum** | Une nutrition **colorée et chaleureuse** : repas en cartes illustrées, macros lisibles et ton bienveillant. | Repas par moment avec icône, anneaux de macros et mascotte pour les états vides. |
| **MacroFactor** | L'**honnêteté des données** : dépense estimée et tendance du poids lissée, expliquées. | Poids en tendance lissée + points bruts ; balance expliquée. |
| **Gentler Streak** | Un ton **doux** et une mascotte qui accompagne sans culpabiliser ; le repos est valorisé. | Pose « Rest » les jours de repos, messages non culpabilisants, séries qui tolèrent un jour off. |
| **Athlytic** | Les **jauges** et la densité maîtrisée des écrans de récupération. | Jauges compactes pour les pas et l'hydratation dans des widgets 1×1. |

## Tendances iOS 26 retenues

- **Liquid Glass** : barre d'onglets flottante et translucide, qui se **réduit au défilement** (`.tabBarMinimizeBehavior(.onScrollDown)`) et réapparaît quand on remonte.
- **Accessoire de barre** (`.tabViewBottomAccessory`) : idéal pour la séance en cours (c'est ce que fait Musique avec la lecture en cours).
- **Bouton d'action séparé** à droite de la barre (`Tab(role: .search)`) ou **orbe central** maison : on choisit l'orbe central, en verre, aux couleurs FADIO.
- **Transitions zoom** carte → écran, **sensoryFeedback** pour l'haptique, **widgets interactifs** et Live Activities déjà en place.
- **Typographie** : SF Pro Rounded pour les chiffres et les titres, chiffres tabulaires.
