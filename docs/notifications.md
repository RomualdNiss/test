# Notifications de l'app iOS

## Ce qui marche sans rien faire

L'iPhone les programme lui-même, même hors ligne :

| Notification | Quand | Réglage |
|---|---|---|
| Repos terminé | à la fin du repos, avec la série suivante et les boutons « Fait » et « +30 s » | Réglages › Notifications |
| Série suivante | trois minutes après la fin du repos, si la série n'est pas validée | Réglages › Notifications |
| Séance oubliée | 45 minutes sans aucun geste | Réglages › Notifications |
| Pesée, repas, eau, séance, bilan du soir | à l'heure choisie, sauf si c'est déjà noté | Réglages › Notifications › Rappels |
| Bilan de la semaine | le lundi à 8 h 30 | Réglages › Notifications › Rappels |

L'interrupteur en haut de Réglages › Notifications (`DeviceProfileModel.notificationsOn`) coupe tout : les amis, la séance,
le jeûne et les rappels. Les choix de chaque sorte restent gardés.

Code : `WorkoutAlertPlan` et `RestNotifier` pour la séance, `ReminderPlanner` et `ReminderCenter` pour les rappels.

## Ce qui demande le serveur

Réactions, commentaires et demandes d'amis partent du serveur FitTrack, par le service d'Apple (APNs).
L'app s'inscrit depuis la version qui porte `FadioRemotePush: true` dans `project.yml` ; rien n'arrive tant que
le serveur n'a pas sa clé APNs.

Pour refaire l'installation (nouvel identifiant d'app, nouvelle clé), dans l'ordre :

1. Suivre `docs/notifications-ios.md` du dépôt du serveur : clé APNs, migration v73, variables Vercel, déploiement.
2. Sur <https://developer.apple.com/account>, cocher **Push Notifications** sur l'identifiant de l'app.
3. Régénérer le profil de provisionnement de l'app et le remplacer dans Codemagic. Il est importé à la main :
   sans cette étape, la signature échoue dès que l'app demande le droit ci-dessous.
4. Dans `project.yml`, ajouter à l'app le droit `aps-environment: production` et passer `FadioRemotePush` à `true`.
5. Refaire un build TestFlight, puis vérifier avec `POST /api/v2/push/test`.

L'autorisation d'iOS est proposée une fois, juste après l'écran Santé (`NotificationOfferGate`). « L'activité de mes
amis » est cochée d'office ; décochée, l'iPhone reste inscrit avec `friends: false` et le serveur ne lui envoie rien.
Pour savoir pourquoi un iPhone ne reçoit rien, regarder sa ligne dans `apns_devices` : absente, l'autorisation manque ;
présente avec `friends: false`, le réglage est éteint.

Le bilan du lundi reste programmé par l'iPhone, même inscrit : l'app s'inscrit avec `reports: false`, pour que le
serveur ne l'envoie pas une deuxième fois. Aucune planification du serveur n'est nécessaire.

Toucher une notification du serveur ouvre l'écran d'après son `type` (`NotificationLink`), jamais d'après son
adresse, qui est celle du site web.
