import Foundation

/// Une destination ouverte depuis l'extérieur : lien `fadiotest://…`, action rapide, intent Siri, widget.
///
/// Un lien ne fait que **naviguer** : il n'écrit jamais rien (n'importe quelle app peut ouvrir
/// une URL `fadiotest://`). Les écritures passent par les App Intents, que l'utilisateur déclenche lui-même.
public enum DeepLink: Hashable, Sendable {
    case today
    case training
    case nutrition
    case social
    /// Le profil (ouvert par-dessus Aujourd'hui).
    case profile
    /// Feuille d'eau du jour. `milliliters` est indicatif (la feuille ne se pré-remplit pas encore).
    case water(milliliters: Int?)
    case weight
    case recovery
    /// Ajouter à un repas (`slot` : `breakfast`, `lunch`, `dinner`, `snack`… ; nil = deviné à l'heure).
    case meal(slotKey: String?, query: String?)
    case camera(CameraMode)
    /// Démarrer la séance du jour (ou reprendre celle en cours).
    case startWorkout
    /// Reprendre la séance en cours (sinon : rien à reprendre → Aujourd'hui).
    case resumeWorkout
    case programs
    case history
    case draft(id: String)
    case dataQuality
    case insight
    case notifications
    case friends
    /// Une personne à ajouter, par son pseudo (`fadiotest://social/lea`).
    case person(username: String)
    /// Une publication et ses commentaires.
    case post(id: String)
    case settings
    /// Un écran sans paramètre (`fadiotest://screen/energy`, `…/screen/leaderboard`…).
    case screen(AppScreen)

    public static let scheme = "fadiotest"

    /// Lit `fadiotest://chemin?param=…`. Rend nil pour un autre schéma ou un chemin inconnu.
    public init?(url: URL) {
        guard let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
              components.scheme?.lowercased() == Self.scheme else { return nil }
        // `fadiotest://log/water` : « log » est l'hôte ; `fadiotest:///log/water` ou `fadiotest:log/water` : tout est dans le chemin.
        var segments: [String] = []
        if let host = components.host, !host.isEmpty { segments.append(host) }
        segments += components.path.split(separator: "/").map(String.init)
        segments = segments.map { $0.removingPercentEncoding ?? $0 }
        var query: [String: String] = [:]
        for item in components.queryItems ?? [] {
            if let value = item.value, !value.isEmpty { query[item.name.lowercased()] = value }
        }
        guard let link = Self.parse(segments.map { $0.lowercased() }, original: segments, query: query) else { return nil }
        self = link
    }

    private static func parse(_ path: [String], original: [String], query: [String: String]) -> DeepLink? {
        switch path.first {
        case nil, "today": return path.count <= 1 ? .today : nil
        // « week » et « you » : anciens liens (onglets d'avant la refonte), toujours acceptés.
        case "training", "week": return .training
        case "nutrition": return .nutrition
        case "social":
            // Le pseudo ouvre seulement la recherche : rien n'est envoyé depuis un lien.
            guard path.count == 2, let username = SocialInvite.handle(path[1]) else { return .social }
            return .person(username: username)
        case "profile", "you": return .profile
        case "settings": return .settings
        case "notifications": return .notifications
        case "friends": return .friends
        case "data-quality", "dataquality": return .dataQuality
        case "insight", "review": return .insight
        case "camera":
            let mode = (path.count > 1 ? path[1] : query["mode"]?.lowercased()).flatMap(CameraMode.init(rawValue:))
            return .camera(mode ?? .auto)
        case "meal":
            return .meal(slotKey: query["slot"].map { $0.lowercased() }, query: query["q"] ?? query["query"])
        case "log":
            guard path.count == 2 else { return nil }
            switch path[1] {
            case "water": return .water(milliliters: query["ml"].flatMap(Self.milliliters))
            case "weight": return .weight
            case "recovery": return .recovery
            case "meal": return .meal(slotKey: query["slot"].map { $0.lowercased() }, query: query["q"] ?? query["query"])
            default: return nil
            }
        case "workout":
            switch path.count > 1 ? path[1] : "start" {
            case "start": return .startWorkout
            case "resume": return .resumeWorkout
            case "programs": return .programs
            case "history": return .history
            default: return nil
            }
        case "screen":
            guard path.count == 2, let screen = AppScreen(rawValue: path[1]) else { return nil }
            return .screen(screen)
        case "post":
            guard original.count == 2, !original[1].isEmpty else { return nil }
            return .post(id: original[1])
        case "draft":
            guard original.count == 2, !original[1].isEmpty else { return nil }
            return .draft(id: original[1])
        default:
            return nil
        }
    }

    /// Une quantité d'eau plausible (1 ml à 5 L), sinon nil.
    private static func milliliters(_ text: String) -> Int? {
        guard let value = Int(text), (1...5000).contains(value) else { return nil }
        return value
    }

    /// L'URL canonique de cette destination (pour les widgets).
    public var url: URL {
        var components = URLComponents()
        components.scheme = Self.scheme
        var items: [URLQueryItem] = []
        switch self {
        case .today: components.host = "today"
        case .training: components.host = "training"
        case .nutrition: components.host = "nutrition"
        case .social: components.host = "social"
        case .profile: components.host = "profile"
        case .settings: components.host = "settings"
        case .notifications: components.host = "notifications"
        case .friends: components.host = "friends"
        case .dataQuality: components.host = "data-quality"
        case .insight: components.host = "insight"
        case .camera(let mode):
            components.host = "camera"
            if mode != .auto { components.path = "/" + mode.rawValue }
        case .meal(let slot, let query):
            components.host = "meal"
            if let slot { items.append(URLQueryItem(name: "slot", value: slot)) }
            if let query { items.append(URLQueryItem(name: "q", value: query)) }
        case .water(let ml):
            components.host = "log"
            components.path = "/water"
            if let ml { items.append(URLQueryItem(name: "ml", value: String(ml))) }
        case .weight:
            components.host = "log"
            components.path = "/weight"
        case .recovery:
            components.host = "log"
            components.path = "/recovery"
        case .startWorkout:
            components.host = "workout"
            components.path = "/start"
        case .resumeWorkout:
            components.host = "workout"
            components.path = "/resume"
        case .programs:
            components.host = "workout"
            components.path = "/programs"
        case .history:
            components.host = "workout"
            components.path = "/history"
        case .person(let username):
            components.host = "social"
            components.path = "/" + username
        case .post(let id):
            components.host = "post"
            components.path = "/" + id
        case .draft(let id):
            components.host = "draft"
            components.path = "/" + id
        case .screen(let screen):
            components.host = "screen"
            components.path = "/" + screen.rawValue
        }
        components.queryItems = items.isEmpty ? nil : items
        return components.url ?? URL(string: "fadiotest://today")!
    }

    /// Ce que le routeur doit faire, pour le jour `today` de l'utilisateur.
    /// `fromURL` : la destination vient d'une URL (que n'importe quelle app peut ouvrir) ; elle ne doit
    /// alors rien créer : « démarrer la séance » reprend celle en cours ou ouvre les programmes.
    public func command(today: DayKey, fromURL: Bool = false) -> SurfaceCommand {
        switch self {
        case .today: return .show(.today)
        case .training: return .show(.training)
        case .nutrition: return .show(.nutrition)
        case .social: return .show(.social)
        case .profile: return .showProfile
        case .water: return .present(.today(.water(day: today)), on: .today)
        case .weight: return .present(.today(.weight(day: today)), on: .today)
        case .recovery: return .present(.today(.recovery(day: today)), on: .today)
        case .meal(let slot, let query): return .present(.nutrition(.logMeal(day: today, slotKey: slot, query: query)), on: .today)
        case .camera(let mode): return .presentFull(.nutrition(.camera(day: today, slotKey: nil, mode: mode)), on: .today)
        case .startWorkout: return fromURL ? .resumeOrPrograms : .startWorkout
        case .resumeWorkout: return .resumeWorkout
        case .programs: return .present(.workout(.programs), on: .training)
        case .history: return .present(.workout(.history), on: .training)
        case .draft(let id): return .present(.today(.draft(id: id)), on: .today)
        case .dataQuality: return .present(.today(.dataQuality), on: .today)
        case .post(let id): return .present(.you(.comments(postId: id)), on: .social)
        case .insight: return .present(.today(.insight(periodStart: nil)), on: .today)
        case .notifications: return .present(.you(.notifications), on: .social)
        case .friends: return .present(.you(.friends), on: .social)
        case .person(let username): return .present(.social(.findFriend(username: username)), on: .social)
        case .settings: return .present(.settings(.settings), on: .today)
        case .screen(let screen): return screen.command(today: today)
        }
    }
}

/// Une action de navigation, appliquée par l'app à son `AppRouter`.
public enum SurfaceCommand: Equatable, Sendable {
    case show(AppTab)
    /// Ouvre le profil par-dessus Aujourd'hui.
    case showProfile
    case present(SheetRoute, on: AppTab)
    case presentFull(FullScreenRoute, on: AppTab)
    /// Démarrer la séance du jour ; reprendre celle en cours s'il y en a une (voir `WorkoutLauncher`).
    case startWorkout
    /// Reprendre la séance en cours, sinon ne rien démarrer.
    case resumeWorkout
    /// Venu d'une URL : reprendre la séance en cours, sinon ouvrir les programmes (rien n'est créé).
    case resumeOrPrograms

    /// Ce qu'ouvre `resumeOrPrograms` quand il n'y a rien à reprendre.
    public static let programsFallback = SurfaceCommand.present(.workout(.programs), on: .training)
}

@MainActor
public extension AppRouter {
    /// Applique une commande qui ne demande pas de lecture réseau (`show`, `present…`).
    /// Rend false pour `startWorkout` / `resumeWorkout`, que l'app résout avec `WorkoutLauncher`.
    @discardableResult
    func apply(_ command: SurfaceCommand) -> Bool {
        switch command {
        case .show(let tab):
            dismissFullScreen()
            show(tab)
            if liveWorkout != nil { minimizeWorkout() }
            return true
        case .showProfile:
            if liveWorkout != nil { minimizeWorkout() }
            showProfile()
            return true
        case .present(let route, let tab):
            if liveWorkout != nil { minimizeWorkout() }
            show(tab)
            present(route)
            return true
        case .presentFull(let route, let tab):
            if liveWorkout != nil { minimizeWorkout() }
            show(tab)
            present(route)
            return true
        case .startWorkout, .resumeWorkout, .resumeOrPrograms:
            return false
        }
    }
}
