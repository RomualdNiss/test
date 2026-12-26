// Fichier du domaine Social (lot 5 de la refonte). Ajouter des cas est libre.

/// Une feuille du domaine Social (défis, classement détaillé, confidentialité…).
public enum SocialSheet: Hashable, Sendable {
    /// Les défis entre amis.
    case challenges
    /// Créer un défi.
    case newChallenge
    /// Le classement entre amis, détaillé.
    case leaderboard
    /// Un défi avec cet ami, déjà coché.
    case challengeFriend(userId: String)
    /// Qui voit mon profil, et ce que chacun en voit.
    case privacy
    /// Ajouter un ami : recherche, profil à partager, demandes.
    case invite
    /// Le même écran, avec ce pseudo déjà cherché (lien de profil).
    case findFriend(username: String)
    /// Mon QR code.
    case qrCode
    /// Écrire une publication, avec ou sans séance.
    case newPost
    /// La séance complète d'une publication (lecture seule).
    case sharedWorkout(postId: String)
}

/// Les trois parties de l'onglet Social.
public enum SocialSection: String, CaseIterable, Hashable, Sendable {
    case feed, challenges, leaderboard
}
