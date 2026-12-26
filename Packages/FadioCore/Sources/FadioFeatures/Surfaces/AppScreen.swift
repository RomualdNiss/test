import Foundation

/// Les écrans sans paramètre qu'un lien `fadiotest://screen/<nom>` peut ouvrir
/// (raccourcis, widgets, captures d'écran du CI). Ils ne font que naviguer.
public enum AppScreen: String, CaseIterable, Hashable, Sendable {
    // Aujourd'hui
    case energy
    case weightProjection = "weight-projection"
    case evening
    case sleep
    case actions
    // Entraînement
    case exercises
    case progression
    case trainingLoad = "training-load"
    case plates
    case warmup
    case express
    case duo
    // Nutrition
    case recipes
    case myFoods = "my-foods"
    case fasting
    case shoppingList = "shopping-list"
    // Social
    case challenges
    case newChallenge = "new-challenge"
    case leaderboard
    case privacy
    case invite
    case qrCode = "qr-code"
    case newPost = "new-post"
    // Profil et réglages
    /// Profil › Mes stats (semaine, mois, année).
    case recap
    /// Profil › Mon mois.
    case month
    /// Profil › Journal.
    case journal
    /// Profil › Badges.
    case badges
    /// Profil › Connexions et données (feuille, par-dessus Aujourd'hui).
    case connections
    /// Réglages › Connexions : Apple Santé et autres intégrations.
    case integrations
    /// Réglages › Notifications.
    case notificationSettings = "notification-settings"
    /// Réglages › Notifications › Rappels.
    case reminders
    /// Réglages › Objectif et plan.
    case goalPlan = "goal-plan"

    /// La feuille ouverte, et l'onglet derrière elle.
    public func command(today: DayKey) -> SurfaceCommand {
        switch self {
        case .energy: return .present(.today(.energy(day: today)), on: .today)
        case .weightProjection: return .present(.today(.weightProjection), on: .today)
        case .evening: return .present(.today(.evening(day: today)), on: .today)
        case .sleep: return .present(.today(.sleepPerformance), on: .today)
        case .actions: return .present(.today(.actions), on: .today)
        case .exercises: return .present(.workout(.exerciseCatalog), on: .training)
        case .progression: return .present(.workout(.progression), on: .training)
        case .trainingLoad: return .present(.workout(.trainingLoad), on: .training)
        case .plates: return .present(.workout(.plates(weightKg: nil)), on: .training)
        case .warmup: return .present(.workout(.warmup(weightKg: nil)), on: .training)
        case .express: return .present(.workout(.express), on: .training)
        case .duo: return .present(.workout(.duo), on: .training)
        case .recipes: return .present(.nutrition(.recipes), on: .nutrition)
        case .myFoods: return .present(.nutrition(.myFoods), on: .nutrition)
        case .fasting: return .present(.nutrition(.fasting), on: .nutrition)
        case .shoppingList: return .present(.nutrition(.shoppingList), on: .nutrition)
        case .challenges: return .present(.social(.challenges), on: .social)
        case .newChallenge: return .present(.social(.newChallenge), on: .social)
        case .leaderboard: return .present(.social(.leaderboard), on: .social)
        case .privacy: return .present(.social(.privacy), on: .social)
        case .invite: return .present(.social(.invite), on: .social)
        case .qrCode: return .present(.social(.qrCode), on: .social)
        case .newPost: return .present(.social(.newPost), on: .social)
        case .recap: return .present(.you(.recap), on: .today)
        case .month: return .present(.you(.monthGoals), on: .today)
        case .journal: return .present(.you(.journal), on: .today)
        case .badges: return .present(.you(.badges), on: .today)
        case .notificationSettings: return .present(.settings(.notifications), on: .today)
        case .reminders: return .present(.settings(.reminders), on: .today)
        case .goalPlan: return .present(.settings(.goalPlan), on: .today)
        case .connections: return .present(.you(.connections), on: .today)
        case .integrations: return .present(.settings(.integrations), on: .today)
        }
    }
}
