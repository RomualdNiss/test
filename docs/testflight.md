# Fadio App sur TestFlight

Le 18 décembre 2026, Apple affiche [Fadio App 0.1.0 (2)](https://appstoreconnect.apple.com/teams/ab8e0934-aa9f-4bbd-815c-92335b41ef35/apps/6849024128/testflight/ios/c6b0b4c7-1f33-4468-9fda-b59af8734103) « En cours de test » pour 90 jours. Le groupe interne contient une build et un testeur, le titulaire du compte au statut « Invité ». Fadio – Sport & Nutrition reste approuvée dans son propre TestFlight, avec 80 jours restants au moment du contrôle. Aucune soumission publique ou externe.

La première archive a été refusée à l'envoi avec le code 90683. Apple exigeait aussi le texte NSHealthUpdateUsageDescription pour Santé. La révision `478d1df` le fournit en français et anglais et le vérifie avant envoi. Les demandes d’accès Santé restent en lecture seule. La [CI](https://github.com/RomualdNiss/test/actions/runs/50259629879) a validé 443 tests Swift, les textes, le simulateur et la Release. [Codemagic](https://codemagic.io/app/6b243456d378978e34d5b6c1/build/6b24f2a36ab779f54a435428) a signé et vérifié la seconde archive avant le transfert. Les deux variables publiques de connexion sont protégées dans le groupe `fadio_ios` du projet `test`.

Les essais ci-dessous ont précédé la séparation des identifiants. Le serveur et les comptes restent communs.

## Vérifications du 17 décembre 2026

Branche `codex/fadio-testflight`, issue de `9d99f1f`. Serveur étudié dans `RomualdNiss/FitTrack` à la révision `79fb83e`. La révision déployée et cette révision Git peuvent différer.

### Appels réels

Le domaine initial `fittrack.pixelprestige.fr` renvoie NXDOMAIN. Aucun échange HTTP ni requestId sur cet hôte. L'adresse de production utilisée par la configuration Codemagic existante, `https://fit-track-eight-iota.vercel.app`, répond et utilise le même projet Supabase que la configuration FitTrack locale. L'app utilise donc son chemin `/api/v2`.

| Vérification | Résultat |
| --- | --- |
| GET /doc/api | HTTP 200, page HTML |
| POST /api/v2/client-errors sans session, corps `{"message":"Test technique Fadio iOS sans session"}` | HTTP 200, ok vrai, requestId `5ea5b96d-e8d3-46a2-8487-a0be529ad7af` |
| GET /api/v2/workouts/exercise-units sans corps ni session | HTTP 401 attendu, `missing-bearer-token`, requestId `ee15655d-729e-40b6-a6d5-c8aab8db437a` |
| GET /api/v2/mcp/oauth/metadata | Émetteur sur la même origine Vercel |
| Paramètres publics Supabase Auth | E-mail actif, Apple activé le 24 décembre 2026 (`fr.pixelprestige.fadio.test`), Google à activer |
| Recherche « squat » via le connecteur FitTrack | Un résultat du catalogue avec identifiant. Ce test ne couvre pas la connexion native. |

### Appels authentifiés avec le compte dédié

Connexion e-mail et mot de passe réussie via Supabase Auth. Les vérifications HTTP ci-dessous sont distinctes des tests du simulateur. Les données fictives créées sont conservées sur le compte de test pour reproduire les écrans. Aucune modification du compte personnel.

| Parcours | Réponse observée |
| --- | --- |
| Profil et inscription | GET profil et statut 200. État initial incomplet. POST de fin d'inscription avec sexe masculin, 175 cm, 75 kg, puis GET avec completed vrai |
| Journée et plan | GET /days/today 200, initialement sans entrée. Eau 250 ml et poids 75 kg acceptés. Après relecture, session et poop textuels, waistCm numérique. Réglages, objectifs, énergie et statuts disponibles |
| Nutrition | Recherche de riz et code-barres 3017620422003 réussis. Aliment personnel, repas et recette créés (201). Deux ajouts dont la recette via foodItemId, avec itemId reçu. Historique avec useCount. La date du repas est entryDate |
| Programme et séance | Création du programme, du jour, de son exercice et de la séance (201). Un exercice copié par le serveur. Démarrage, pause et reprise avec corps vide JSON (200). Ajout d'un exercice et d'une série (201). Fin (200), statut completed relu. Noms sous exercise.name |
| Catalogue et planning | Adoption sur un exercice sans historique après aperçu (201). GET des unités et préférences (200). Planning du 21 au 27 décembre 2026 avec les jours 1 et 0, deux séances relues lundi 21 et dimanche 27 |
| Objectifs | PATCH de décembre sur une liste vide, résultat achieved conservé |
| Social | GET du fil avec before ISO, publications, demandes et notifications (200). Enveloppes conformes. Aucun message, demande ni réaction envoyé |
| Intégrations et export | Fournisseurs myfitnesspal, garmin et appleHealth reçus. Journal et export complet lus (200), sans sauvegarde du contenu |
| IA | Le serveur fournit openaiApiKeyConfigured. Valeur fausse sur ce compte. Aucun appel IA facturable |

Aucune erreur 5xx observée. La confirmation des écrans et de la reprise réseau sur appareil reste distincte.

### Test natif sur simulateur

Le [test connecté du 17 décembre](https://github.com/RomualdNiss/test/actions/runs/50131999223) est passé sur le commit `26c9c1a`. Le premier essai sans signature a échoué à l’étape journée. Le second avec signature locale a isolé un blocage à l’accueil. Les éléments de `requiredFields` sont des objets avec `key` et `label`. Le décodeur accepte désormais aussi les chaînes simples.

Le test hébergé dans l’application appelle Supabase Auth puis vérifie la session, le routage, le profil, l’énergie et les objectifs, les réglages, MyFitnessPal, la recherche d’aliment, le code-barres, l’historique, les séances terminées et leur détail, les programmes et l’export du journal. Une erreur de transport simulée a retenu 100 ml d’eau dans la file. Après réouverture de la file et envoi réel, la journée relue contenait exactement 100 ml de plus. Ce test n’actionne pas le mode avion physique et ne parcourt pas chaque vue tactile.

Le workflow isolé utilise temporairement le secret GitHub `FADIO_SIMULATOR_XCCONFIG` contenant uniquement les deux paramètres publics Supabase et les champs FITTRACK_E2E_EMAIL et FITTRACK_E2E_PASSWORD du compte de test. Il ajoute 100 ml à chaque essai réussi. Le secret a été retiré après le test. Le compte doit contenir au moins une séance terminée avec exercices, un programme et un historique alimentaire. Aucun artefact du compte de test n’est publié.

### Contrats vérifiés dans le code serveur

- Les créations renvoient `/session/id`, `/routine/id`, `/meal/id`, `/food/id`, `/exercise/id` pour un exercice personnel et `/itemId` pour une ligne de repas. Les jours et exercices de programme sont dans `routine.days`, les exercices et séries dans `session.exercises`. La file retrouve l'objet par son parent et son indice envoyé. Une correspondance ambiguë reste non résolue.
- Les séries commencent à 1. Créer une séance avec `sourceRoutineDayId` copie les exercices. Pour une séance lancée depuis un programme, l'app conserve le jour localement et transmet seulement le programme, puis écrit chaque exercice avec son identifiant local. Cela évite les doublons hors ligne. Le lien au jour précis manque donc sur le serveur pour ces séances.
- Adoption d'un exercice du catalogue sous un nom distinct avec `{"name":"…"}`. Pause et reprise ignorent le corps, donc `{}` suffit. Unités dans `overrides`. Planning de 1 à 26 semaines, dimanche 0 et lundi 1.
- Analyse de repas dans `items`, code-barres dans `food`, historique dans `history` avec `food`, `useCount`, `lastUsedAt` et `mealSlotKey`. Une recette est un aliment et son identifiant sert de `foodItemId`. Aucune liste GET dédiée aux seuls aliments personnels trouvée.
- Mensurations à plat en cm, `bodyFatPercent`, `session` et `poop` textuels. PATCH mensuel avec `goals`, `title`, `type` et `outcome`. Préserver les attributs numériques et automatiques car la liste est remplacée.
- Demandes dans `incoming` et `outgoing`, avec `requester` et `addressee`. Réactions dans `byType` et `mine`. Notifications dans `notifications`, avec `relatedUser` et liens dans `payload`. Fil dans `items`, publications et événements. Le curseur `before` est une date ISO. Fournisseurs `garmin` et `myfitnesspal`.
- Brouillons ChatGPT accessibles par identifiant, aucune liste trouvée. Seule l'approbation est prise en charge côté serveur. Ignorer masque le brouillon sur cet appareil.

## Vérifications automatiques

La [CI de la révision 26c9c1a](https://github.com/RomualdNiss/test/actions/runs/50131999269) est verte. Les 443 tests Swift Linux passent, le contrôle des textes signale 0 erreur, les tests iOS et les captures de démonstration réussissent. La Release non signée pour iPhone contient l'extension et les deux manifestes. Le contrôle a validé les versions, les indicateurs de chiffrement, les libellés de permission et l'absence de l'argument de démonstration. La lecture Santé demande uniquement les pas et le poids. Le script d'envoi a été vérifié avec bash -n, sans exécuter d'envoi.

## Deux applications distinctes sur TestFlight

La [CI de Fadio App](https://github.com/RomualdNiss/test/actions/runs/50256528858) a validé le nom et les identifiants de la variante sur le commit `9317db5`.

La nouvelle fiche [Fadio App](https://appstoreconnect.apple.com/apps/6849024128/distribution) utilise le français et l’UGS `FADIO-APP-IOS-TEST`. La fiche [Fadio – Sport & Nutrition](https://appstoreconnect.apple.com/apps/6844023697/distribution) reste indépendante. Les deux apps synchronisent les données du même compte FitTrack. Utiliser un compte dédié pour les essais.

Apple Developer a enregistré `fr.pixelprestige.fadio.test` et `fr.pixelprestige.fadio.test.widgets` dans l’équipe `F562DX573V`. Les deux cibles utilisent uniquement le groupe `group.fr.pixelprestige.fadio.test`. Seule la cible principale demande HealthKit et la connexion Apple. Les profils de distribution sont importés dans Codemagic sous les références `fadio_app_testflight` et `fadio_app_widgets_testflight`.

Avant la décision de séparer les apps, les capacités Santé, connexion Apple et App Groups ont été activées sur l’ancien identifiant. Le groupe et le widget sans suffixe de test ont été créés. Régénérer le profil de cet ancien identifiant avant son prochain envoi. Les builds déjà distribuées restent indépendantes de cette opération.

La description française et le contact de retour sont enregistrés. Le groupe « Fadio App interne » contient le titulaire du compte. L’ajout de builds est manuel. Le workflow `fadio-testflight` génère un numéro depuis `PROJECT_BUILD_NUMBER`, vérifie l’IPA et charge la build sans soumission en revue publique ou bêta externe. Il requiert uniquement `SUPABASE_URL` et `SUPABASE_ANON_KEY` pour la configuration applicative. Aucun identifiant de test ne doit être transmis au workflow.

## Vérifications complémentaires

1. Vérifier les deux icônes côte à côte sur iPhone, le widget et l’ouverture de Fadio App depuis son widget.
2. Dans Supabase, Authentication → Providers → Apple, activer Apple et ajouter `fr.pixelprestige.fadio.test` aux identifiants clients. L'app appelle `signInWithIdToken` avec nonce. Le flux OAuth web avec Services ID et secret est distinct du [flux natif Supabase](https://supabase.com/docs/guides/auth/social-login/auth-apple).
3. La fonction serveur `deleteAccount` supprime les données et le compte Supabase sans révocation Apple explicite. Pour un compte Apple, proposer une réauthentification, transmettre le code d'autorisation éphémère au serveur authentifié, l'échanger côté serveur, vérifier que le sujet Apple correspond au compte, puis révoquer le jeton avant effacement. Garder la clé de signature côté serveur uniquement, traiter les échecs et prévoir la procédure manuelle pour les anciens comptes sans jeton selon [Apple TN3194](https://developer.apple.com/documentation/technotes/tn3194-handling-account-deletions-and-revoking-tokens-for-sign-in-with-apple). Aucun compte supprimé pendant les tests.
4. Sur un compte dédié, tester la connexion e-mail puis Apple, l'accueil initial, Aujourd'hui, barre, Semaine, Toi, repas, code-barres, photo si configurée, séance complète, mesures, eau, réglages, plan et export. Vérifier en mode avion puis après reconnexion les identifiants, les doublons et les erreurs de décodage. Les captures de démonstration ne valident pas ces parcours connectés.
5. Pour une future revue externe, préparer un compte de démonstration dédié. Vérifier les déclarations de confidentialité avec les traitements réels du serveur et des SDK. L'icône provisoire est en RVB 1024 × 1024 sans alpha.

## Réglages Supabase pour la connexion

- **Redirect URLs** (fait le 24 décembre 2026) : `fadiotest://auth-callback` (retour de Google, et marque des demandes de code faites par l'app).
- **Modèle « Reset password »** (fait le 24 décembre 2026) : l'app attend un code, la webapp un lien. Le modèle choisit selon `{{ .RedirectTo }}` : `{{ .Token }}` si l'adresse est `fadiotest://auth-callback`, sinon `{{ .ConfirmationURL }}`.
- **Google** (à faire par le propriétaire) : créer un identifiant OAuth « Application Web » dans Google Cloud, avec l'adresse de retour affichée par Supabase, puis coller l'ID et le secret dans Authentication → Providers → Google. L'app n'affiche le bouton qu'une fois Google activé (`/auth/v1/settings`).
