import Foundation

/// Les alertes d'une séance en cours : fin du repos, série suivante qui attend, séance oubliée.
public struct WorkoutAlertPreferences: Codable, Equatable, Sendable {
    public var restEnd: Bool
    public var nextSet: Bool
    public var idle: Bool

    public init(restEnd: Bool = true, nextSet: Bool = true, idle: Bool = true) {
        self.restEnd = restEnd
        self.nextSet = nextSet
        self.idle = idle
    }
}

/// Le repos annoncé en dernier et la série qui le suit : pour garder la relance une fois le repos fini.
public struct AnnouncedRest: Equatable, Sendable {
    public var endsAt: Date
    public var setID: String?

    public init(endsAt: Date, setID: String?) {
        self.endsAt = endsAt
        self.setID = setID
    }
}

/// Quand sonner, pour l'état actuel de la séance. Une date absente : rien à programmer.
public struct WorkoutAlertPlan: Equatable, Sendable {
    public var restEnd: Date?
    public var nextSet: Date?
    public var idle: Date?
    /// L'objectif de temps du cardio en cours est atteint.
    public var goal: Date?

    /// La série suivante n'est toujours pas validée trois minutes après la fin du repos.
    public static let nextSetDelay: TimeInterval = 3 * 60
    /// Aucun geste depuis trois quarts d'heure : la séance a sans doute été oubliée.
    public static let idleDelay: TimeInterval = 45 * 60
    /// Un chrono de cardio tourne : on ne touche pas l'iPhone pendant une longue sortie.
    public static let cardioIdleDelay: TimeInterval = 3 * 3_600

    public init(restEnd: Date? = nil, nextSet: Date? = nil, idle: Date? = nil, goal: Date? = nil) {
        self.restEnd = restEnd
        self.nextSet = nextSet
        self.idle = idle
        self.goal = goal
    }

    /// `setID` : la série à faire (nil : tout est fait). `isTimed` : une série sans charge ni répétitions (course,
    /// gainage) peut durer longtemps ; on ne la relance pas.
    public init(rest: RestTimer?, setID: String?, isTimed: Bool, isPaused: Bool, previous: AnnouncedRest?,
                cardio: CardioTimer? = nil, preferences: WorkoutAlertPreferences = .init(), now: Date) {
        self.init()
        let isRunning = cardio.map { !$0.isPaused } ?? false
        if preferences.idle { idle = now.addingTimeInterval(isRunning ? Self.cardioIdleDelay : Self.idleDelay) }
        guard !isPaused else { return }
        // Un objectif se demande exprès : il n'a pas de réglage à part.
        if let date = cardio?.goalDate, date > now { goal = date }
        var restEnds: Date?
        if let rest, rest.endsAt > now {
            restEnds = rest.endsAt
            if preferences.restEnd { restEnd = rest.endsAt }
        } else if let previous, previous.setID == setID, previous.endsAt.timeIntervalSince(now) < 0.5 {
            // Le repos vient de finir de lui-même et la série attend toujours.
            restEnds = previous.endsAt
        }
        guard preferences.nextSet, !isTimed, setID != nil, let restEnds else { return }
        let nudge = restEnds.addingTimeInterval(Self.nextSetDelay)
        if nudge > now { nextSet = nudge }
    }
}
