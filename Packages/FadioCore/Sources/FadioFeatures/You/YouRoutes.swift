// Fichier du domaine Toi / Social (agent Toi). Les cas marqués CONTRAT sont utilisés par
// d'autres domaines : ne pas les renommer. Ajouter des cas est libre.

public enum YouSheet: Hashable, Sendable {
    /// CONTRAT : les commentaires d'une publication.
    case comments(postId: String)
    /// CONTRAT : le profil d'un autre utilisateur.
    case profile(userId: String)
    /// CONTRAT : partager une séance terminée dans le fil.
    case shareWorkout(sessionId: String)
    /// CONTRAT : mes notifications.
    case notifications
    /// CONTRAT : amis, demandes et recherche.
    case friends
    /// CONTRAT : badges.
    case badges
    /// CONTRAT : objectifs de performance.
    case objectives
    /// CONTRAT : classement entre amis.
    case leaderboard
    /// CONTRAT : poids et mensurations dans le temps.
    case weightHistory
}
