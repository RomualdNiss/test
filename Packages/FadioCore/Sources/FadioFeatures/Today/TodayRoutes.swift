// Fichier du domaine « Aujourd'hui » (agent Aujourd'hui). Les cas marqués CONTRAT sont utilisés
// par d'autres domaines : ne pas les renommer. Ajouter des cas est libre.

/// Feuilles du domaine Aujourd'hui.
public enum TodaySheet: Hashable, Sendable {
    /// CONTRAT : quantité d'eau libre pour un jour.
    case water(day: DayKey)
    /// CONTRAT : pesée d'un jour.
    case weight(day: DayKey)
    /// CONTRAT : check-in récupération (sommeil, courbatures, humeur…).
    case recovery(day: DayKey)
    /// CONTRAT : un brouillon préparé par ChatGPT, à valider.
    case draft(id: String)
    /// CONTRAT : les incohérences repérées dans les données.
    case dataQuality
    /// CONTRAT : le bilan d'une période (nil = le plus récent).
    case insight(periodStart: DayKey?)
    /// Le panneau d'actions (accessoire du bas) : barre Fadio et gestes rapides.
    case actions
    /// Le détail de la balance énergétique d'un jour (cascade de la dépense et 7 derniers jours).
    case energy(day: DayKey)
    /// La tendance du poids et sa projection vers le poids visé.
    case weightProjection
    /// Le résumé du soir et le plan du lendemain.
    case evening(day: DayKey)
    /// Sommeil et performances.
    case sleepPerformance
}

/// Plein écran du domaine Aujourd'hui (aucun cas de contrat pour l'instant).
public enum TodayFullScreen: Hashable, Sendable {
    /// Une célébration (record, badge…), montrée par-dessus l'app.
    case celebration(id: String)
}
