import Foundation
import Observation

// Les défis (lot Social). FitTrack n'a pas encore de défis côté serveur (tables, routes et notifications à
// créer) : un défi vit sur cet iPhone, ma progression vient de mes séances (API), et les amis invités ne
// voient rien tant que le backend n'existe pas. Le mode démo montre un défi d'exemple, marqué comme tel.

/// Ce qu'un défi compte.
public enum ChallengeMetric: String, Codable, CaseIterable, Sendable {
    /// Séances terminées.
    case workouts
    /// Jours avec au moins une séance terminée.
    case activeDays
    /// Minutes d'entraînement.
    case minutes
    /// Calories actives des séances.
    case calories
}

public enum ChallengePeriod: String, Codable, CaseIterable, Sendable {
    case week, month
}

/// Un participant d'un défi de démonstration (valeur figée).
public struct ChallengeParticipant: Codable, Equatable, Identifiable, Sendable {
    public var id: String
    public var name: String
    /// Le pseudo : retrouve l'ami (et sa photo) si l'identifiant ne correspond pas.
    public var username: String?
    public var value: Double

    public init(id: String, name: String, username: String? = nil, value: Double) {
        self.id = id
        self.name = name
        self.username = username
        self.value = value
    }
}

public struct SocialChallenge: Codable, Equatable, Identifiable, Sendable {
    public var id: String
    public var metric: ChallengeMetric
    public var period: ChallengePeriod
    public var target: Double
    public var start: DayKey
    public var end: DayKey
    /// Les amis invités (ils ne le voient pas encore : pas de backend).
    public var invitedFriendIDs: [String]
    /// Défi d'exemple du mode démo.
    public var isDemo: Bool
    public var demoParticipants: [ChallengeParticipant]

    public init(id: String, metric: ChallengeMetric, period: ChallengePeriod, target: Double, start: DayKey, end: DayKey,
                invitedFriendIDs: [String] = [], isDemo: Bool = false, demoParticipants: [ChallengeParticipant] = []) {
        self.id = id
        self.metric = metric
        self.period = period
        self.target = target
        self.start = start
        self.end = end
        self.invitedFriendIDs = invitedFriendIDs
        self.isDemo = isDemo
        self.demoParticipants = demoParticipants
    }
}

/// Un modèle de défi proposé à la création.
public struct ChallengeTemplate: Equatable, Identifiable, Sendable {
    public var metric: ChallengeMetric
    public var period: ChallengePeriod
    public var target: Double
    public var id: String { "\(metric.rawValue)-\(period.rawValue)-\(Int(target))" }

    public init(metric: ChallengeMetric, period: ChallengePeriod, target: Double) {
        self.metric = metric
        self.period = period
        self.target = target
    }

    public static let all: [ChallengeTemplate] = [
        ChallengeTemplate(metric: .workouts, period: .week, target: 3),
        ChallengeTemplate(metric: .workouts, period: .month, target: 12),
        ChallengeTemplate(metric: .activeDays, period: .month, target: 15),
        ChallengeTemplate(metric: .minutes, period: .week, target: 150),
        ChallengeTemplate(metric: .calories, period: .week, target: 1_500),
    ]

    /// Le pas du réglage de l'objectif, et ses bornes.
    public static func step(for metric: ChallengeMetric) -> Double {
        switch metric {
        case .workouts, .activeDays: return 1
        case .minutes: return 15
        case .calories: return 100
        }
    }

    public static func bounds(for metric: ChallengeMetric, period: ChallengePeriod) -> ClosedRange<Double> {
        switch (metric, period) {
        case (.workouts, .week), (.activeDays, .week): return 1...7
        case (.workouts, .month): return 1...40
        case (.activeDays, .month): return 1...31
        case (.minutes, .week): return 15...1_200
        case (.minutes, .month): return 30...5_000
        case (.calories, .week): return 100...10_000
        case (.calories, .month): return 200...40_000
        }
    }
}

/// Les dates et les calculs d'un défi.
public enum ChallengeRules {
    /// La semaine (lundi → dimanche) ou le mois qui contient `today`.
    public static func range(_ period: ChallengePeriod, containing today: DayKey, context: FadioContext) -> (start: DayKey, end: DayKey) {
        switch period {
        case .week:
            let start = context.weekStart(containing: today)
            return (start, start.adding(days: 6))
        case .month:
            let start = DayKey(firstOfMonth(year: today.year, month: today.month)) ?? today
            let nextYear = today.month == 12 ? today.year + 1 : today.year
            let nextMonth = today.month == 12 ? 1 : today.month + 1
            let next = DayKey(firstOfMonth(year: nextYear, month: nextMonth)) ?? today.adding(days: 30)
            return (start, next.adding(days: -1))
        }
    }

    /// Ma valeur sur la période, à partir de mes séances terminées.
    public static func value(_ metric: ChallengeMetric, sessions: [WorkoutSession], from start: DayKey, to end: DayKey) -> Double {
        let done = sessions.filter { session in
            guard session.status == WorkoutStatus.completed.rawValue,
                  let day = session.entryDate.flatMap({ DayKey(String($0.prefix(10))) }) else { return false }
            return day >= start && day <= end
        }
        switch metric {
        case .workouts:
            return Double(Set(done.map(\.id)).count)
        case .activeDays:
            return Double(Set(done.compactMap { $0.entryDate.map { String($0.prefix(10)) } }).count)
        case .minutes:
            return done.reduce(0) { $0 + max($1.durationSec ?? 0, 0) } / 60
        case .calories:
            return done.reduce(0) { $0 + max($1.energy?.activeCalories ?? 0, 0) }
        }
    }

    /// Jours restants, aujourd'hui compris (0 si le défi est fini).
    public static func daysLeft(_ challenge: SocialChallenge, today: DayKey, context: FadioContext) -> Int {
        guard today <= challenge.end else { return 0 }
        let from = max(today, challenge.start)
        let days = context.calendar.dateComponents([.day], from: context.startOfDay(from), to: context.startOfDay(challenge.end)).day ?? 0
        return days + 1
    }

    /// « 2026-12-01 ».
    static func firstOfMonth(year: Int, month: Int) -> String {
        let monthText = month < 10 ? "0\(month)" : "\(month)"
        return "\(year)-\(monthText)-01"
    }
}

/// Un défi tel que l'écran le montre.
public struct ChallengeSummary: Equatable, Identifiable, Sendable {
    public enum Status: Equatable, Sendable { case upcoming, active, completed, ended }

    public struct Standing: Equatable, Identifiable, Sendable {
        public var id: String
        /// `nil` pour moi.
        public var name: String?
        public var username: String? = nil
        public var value: Double
        public var isMe: Bool
        public var rank: Int

        /// L'ami qui correspond : par identifiant, sinon par pseudo (sans « @ », casse ignorée).
        /// C'est lui qui porte la photo ; `nil` pour moi ou un inconnu.
        public func friend(among friends: [PersonRow]) -> PersonRow? {
            guard !isMe else { return nil }
            if let match = friends.first(where: { $0.id == id }) { return match }
            guard let wanted = Self.normalized(username) else { return nil }
            return friends.first { Self.normalized($0.username) == wanted }
        }

        private static func normalized(_ username: String?) -> String? {
            guard let username else { return nil }
            let trimmed = username.trimmingCharacters(in: .whitespacesAndNewlines)
            let bare = trimmed.hasPrefix("@") ? String(trimmed.dropFirst()) : trimmed
            return bare.isEmpty ? nil : bare.lowercased()
        }
    }

    public var challenge: SocialChallenge
    public var myValue: Double
    /// 0…1.
    public var progress: Double
    public var status: Status
    public var daysLeft: Int
    /// Moi et les participants de démo, du premier au dernier.
    public var standings: [Standing]
    public var id: String { challenge.id }

    public static let meID = "me"

    public static func make(_ challenge: SocialChallenge, sessions: [WorkoutSession], today: DayKey,
                            context: FadioContext) -> ChallengeSummary {
        let mine = ChallengeRules.value(challenge.metric, sessions: sessions, from: challenge.start, to: min(today, challenge.end))
        let progress = challenge.target > 0 ? min(max(mine / challenge.target, 0), 1) : 0
        let status: Status
        if today < challenge.start {
            status = .upcoming
        } else if mine >= challenge.target && challenge.target > 0 {
            status = .completed
        } else if today > challenge.end {
            status = .ended
        } else {
            status = .active
        }
        var entries: [(id: String, name: String?, username: String?, value: Double, isMe: Bool)] = [
            (id: meID, name: nil, username: nil, value: mine, isMe: true),
        ]
        for participant in challenge.demoParticipants {
            entries.append((id: participant.id, name: participant.name, username: participant.username,
                            value: participant.value, isMe: false))
        }
        let sorted = entries.enumerated().sorted { lhs, rhs in
            lhs.element.value != rhs.element.value ? lhs.element.value > rhs.element.value : lhs.offset < rhs.offset
        }.map(\.element)
        var standings: [Standing] = []
        for (index, entry) in sorted.enumerated() {
            let rank: Int
            if let previous = standings.last, previous.value == entry.value {
                rank = previous.rank
            } else {
                rank = index + 1
            }
            standings.append(Standing(id: entry.id, name: entry.name, username: entry.username, value: entry.value,
                                      isMe: entry.isMe, rank: rank))
        }
        return ChallengeSummary(challenge: challenge, myValue: mine, progress: progress, status: status,
                                daysLeft: ChallengeRules.daysLeft(challenge, today: today, context: context),
                                standings: standings)
    }
}

// MARK: Stockage sur l'appareil

/// Où les défis sont gardés (UserDefaults dans l'app, mémoire dans les tests).
public protocol SocialChallengeStoring: AnyObject, Sendable {
    func loadData() -> Data?
    func saveData(_ data: Data?)
}

public final class InMemorySocialChallengeStore: SocialChallengeStoring, @unchecked Sendable {
    private let lock = NSLock()
    private var data: Data?

    public init() {}

    public func loadData() -> Data? { lock.withLock { data } }
    public func saveData(_ data: Data?) { lock.withLock { self.data = data } }
}

/// Les défis de cet iPhone (une liste JSON).
@MainActor
public final class SocialChallengeBook {
    private let store: SocialChallengeStoring
    /// Au plus tant de défis gardés (les plus anciens partent).
    public static let limit = 30

    public init(store: SocialChallengeStoring) {
        self.store = store
    }

    public var challenges: [SocialChallenge] {
        guard let data = store.loadData(),
              let list = try? JSONDecoder().decode([SocialChallenge].self, from: data) else { return [] }
        return list
    }

    public func add(_ challenge: SocialChallenge) {
        var list = challenges.filter { $0.id != challenge.id }
        list.append(challenge)
        if list.count > Self.limit { list.removeFirst(list.count - Self.limit) }
        save(list)
    }

    public func remove(id: String) {
        save(challenges.filter { $0.id != id })
    }

    private func save(_ list: [SocialChallenge]) {
        store.saveData(try? JSONEncoder().encode(list))
    }
}

/// Le défi d'exemple du mode démo (marqué `isDemo`).
public enum SocialChallengeDemo {
    public static func samples(today: DayKey, context: FadioContext) -> [SocialChallenge] {
        let month = ChallengeRules.range(.month, containing: today, context: context)
        return [
            SocialChallenge(id: "demo-month", metric: .workouts, period: .month, target: 12, start: month.start, end: month.end,
                            invitedFriendIDs: ["u-lea", "u-hugo", "u-ines"], isDemo: true,
                            demoParticipants: [
                                // Mêmes identifiants et pseudos que les amis de `DemoServer` : leurs photos suivent.
                                ChallengeParticipant(id: "u-lea", name: "Léa", username: "lea", value: 9),
                                ChallengeParticipant(id: "u-hugo", name: "Hugo", username: "hugo", value: 6),
                                ChallengeParticipant(id: "u-ines", name: "Inès", username: "ines", value: 4),
                            ]),
        ]
    }
}

// MARK: Modèle de l'écran

@MainActor
@Observable
public final class SocialChallengesModel {
    public private(set) var sessions: Loadable<[WorkoutSession]> = .idle
    public private(set) var challenges: [SocialChallenge] = []

    private let context: FadioContext
    private let book: SocialChallengeBook
    private let includeDemo: Bool

    public init(context: FadioContext, book: SocialChallengeBook, includeDemo: Bool = false) {
        self.context = context
        self.book = book
        self.includeDemo = includeDemo
        refreshList()
    }

    /// Les défis en cours d'abord (fin la plus proche), puis à venir, puis finis.
    public var summaries: [ChallengeSummary] {
        let today = context.today
        let done = sessions.value ?? []
        return challenges.map { ChallengeSummary.make($0, sessions: done, today: today, context: context) }
            .sorted { lhs, rhs in
                let a = Self.order(lhs.status), b = Self.order(rhs.status)
                if a != b { return a < b }
                return lhs.challenge.end < rhs.challenge.end
            }
    }

    static func order(_ status: ChallengeSummary.Status) -> Int {
        switch status {
        case .active: return 0
        case .completed: return 1
        case .upcoming: return 2
        case .ended: return 3
        }
    }

    public var hasDemo: Bool { challenges.contains(where: \.isDemo) }

    /// Mes séances terminées sur la période qui couvre tous les défis (une seule lecture).
    public func load() async {
        refreshList()
        let today = context.today
        let starts = challenges.map(\.start)
        guard let from = starts.min() else {
            sessions = .loaded([], isStale: false)
            return
        }
        let to = min(challenges.map(\.end).max() ?? today, today)
        guard from <= to else {
            sessions = .loaded([], isStale: false)
            return
        }
        sessions.startLoading()
        let query = WorkoutSessionQuery(status: .completed, from: from, to: to, limit: WorkoutSessionQuery.maximumLimit)
        let result: Loadable<WorkoutSessionPage> = await context.reader.load(Endpoints.workoutSessions(query), previous: .idle)
        switch result {
        case .loaded(let page, let stale): sessions = .loaded(page.sessions, isStale: stale)
        case .failed(let error, _): sessions = .failed(error, previous: sessions.value)
        default: break
        }
    }

    /// Crée un défi sur la semaine ou le mois en cours.
    @discardableResult
    public func create(metric: ChallengeMetric, period: ChallengePeriod, target: Double, friendIDs: [String],
                       id: String = UUID().uuidString) -> SocialChallenge {
        let range = ChallengeRules.range(period, containing: context.today, context: context)
        let bounds = ChallengeTemplate.bounds(for: metric, period: period)
        let clamped = min(max(target, bounds.lowerBound), bounds.upperBound)
        let challenge = SocialChallenge(id: id, metric: metric, period: period, target: clamped,
                                        start: range.start, end: range.end, invitedFriendIDs: friendIDs)
        book.add(challenge)
        refreshList()
        return challenge
    }

    public func delete(id: String) {
        book.remove(id: id)
        refreshList()
    }

    private func refreshList() {
        var list = book.challenges
        if includeDemo && list.isEmpty {
            list = SocialChallengeDemo.samples(today: context.today, context: context)
        }
        challenges = list
    }
}
