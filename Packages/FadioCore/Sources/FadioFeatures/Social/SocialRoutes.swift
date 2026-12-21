// Fichier du domaine Social (lot 5 de la refonte). Ajouter des cas est libre.

/// Une feuille du domaine Social (défis, classement détaillé, confidentialité…).
public enum SocialSheet: Hashable, Sendable {
    /// Les défis entre amis.
    case challenges
    /// Créer un défi (sur cet iPhone tant que le backend n'existe pas).
    case newChallenge
    /// Le classement entre amis, détaillé.
    case leaderboard
    /// Ce que voient tes amis.
    case privacy
    /// Inviter des amis : lien, QR code, pseudo.
    case invite
    /// La séance complète d'une publication (lecture seule).
    case sharedWorkout(postId: String)
}

/// Les trois parties de l'onglet Social.
public enum SocialSection: String, CaseIterable, Hashable, Sendable {
    case feed, challenges, leaderboard
}
