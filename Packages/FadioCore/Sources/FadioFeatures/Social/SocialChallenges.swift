import Foundation
import Observation

// Les défis entre amis. Le serveur les garde, invite les amis et calcule la progression de chacun depuis ses
// séances. Tant qu'il ne répond pas (hors ligne, ou serveur qui ne les connaît pas encore), un défi créé ici
// attend sur cet iPhone, avec ma progression seule ; il part dès que possible.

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

/// Un participant d'un défi partagé.
public struct ChallengeParticipant: Codable, Equatable, Identifiable, Sendable {
    public var id: String
    public var name: String?
    /// Le pseudo : retrouve l'ami (et sa photo) si l'identifiant ne correspond pas.
    public var username: String?
    public var avatarURL: URL?
    public var isMe: Bool
    /// Faux tant que l'ami invité n'a pas répondu.
    public var hasJoined: Bool
    /// `nil` tant qu'on ne peut pas la voir : l'ami n'a pas rejoint, ou je n'ai pas encore répondu.
    public var value: Double?

    public init(id: String, name: String?, username: String? = nil, avatarURL: URL? = nil, isMe: Bool = false,
                hasJoined: Bool = true, value: Double?) {
        self.id = id
        self.name = name
        self.username = username
        self.avatarURL = avatarURL
        self.isMe = isMe
        self.hasJoined = hasJoined
        self.value = value
    }
}

/// Ce que le serveur sait d'un défi partagé.
public struct ChallengeShare: Codable, Equatable, Sendable {
    public var isOwner: Bool
    /// Un ami m'invite, je n'ai pas encore répondu.
    public var isInvitation: Bool
    public var ownerName: String?
    public var participants: [ChallengeParticipant]

    public init(isOwner: Bool, isInvitation: Bool = false, ownerName: String? = nil, participants: [ChallengeParticipant]) {
        self.isOwner = isOwner
        self.isInvitation = isInvitation
        self.ownerName = ownerName
        self.participants = participants
    }
}

public struct SocialChallenge: Codable, Equatable, Identifiable, Sendable {
    public var id: String
    public var metric: ChallengeMetric
    public var period: ChallengePeriod
    public var target: Double
    public var start: DayKey
    public var end: DayKey
    /// Les amis à inviter quand le défi partira.
    public var invitedFriendIDs: [String]
    /// Déjà confié à la file d'envoi (`nil` : non).
    public var isSent: Bool?
    /// `nil` : le défi n'est encore que sur cet iPhone.
    public var share: ChallengeShare?

    public init(id: String, metric: ChallengeMetric, period: ChallengePeriod, target: Double, start: DayKey, end: DayKey,
                invitedFriendIDs: [String] = [], share: ChallengeShare? = nil) {
        self.id = id
        self.metric = metric
        self.period = period
        self.target = target
        self.start = start
        self.end = end
        self.invitedFriendIDs = invitedFriendIDs
        self.share = share
    }

    /// Un défi du serveur ; `nil` si cette version de l'app ne connaît pas ce qu'il compte.
    init?(_ record: ChallengeRecord) {
        guard let metric = ChallengeMetric(rawValue: record.metric), let period = ChallengePeriod(rawValue: record.period) else { return nil }
        let participants = record.participants.map { member -> ChallengeParticipant in
            let person = PersonRow(member.user)
            return ChallengeParticipant(id: person.id, name: person.title, username: person.username, avatarURL: person.avatarURL,
                                        isMe: member.isMe, hasJoined: member.status == "joined", value: member.value)
        }
        self.init(id: record.id, metric: metric, period: period, target: record.target, start: record.start, end: record.end,
                  share: ChallengeShare(isOwner: record.isOwner, isInvitation: record.myStatus == "invited",
                                        ownerName: participants.first { $0.id == record.ownerId }?.name,
                                        participants: participants))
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
        public var avatarURL: URL? = nil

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
    /// Ceux qui participent, du premier au dernier.
    public var standings: [Standing]
    /// Les amis invités qui n'ont pas encore répondu.
    public var waitingCount: Int
    /// Ceux qui ont rejoint le défi.
    public var joinedCount: Int
    public var isInvitation: Bool { challenge.share?.isInvitation ?? false }
    public var id: String { challenge.id }

    public static let meID = "me"

    public static func make(_ challenge: SocialChallenge, sessions: [WorkoutSession], today: DayKey,
                            context: FadioContext) -> ChallengeSummary {
        // Partagé : la valeur du serveur, comptée comme celle des autres. Sinon, mes séances lues ici.
        let shared = challenge.share?.participants
        let mine = shared.map { list in list.first(where: \.isMe)?.value ?? 0 }
            ?? ChallengeRules.value(challenge.metric, sessions: sessions, from: challenge.start, to: min(today, challenge.end))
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
        let joined = (shared ?? [ChallengeParticipant(id: meID, name: nil, isMe: true, value: mine)]).filter { $0.value != nil }
        let sorted = joined.enumerated().sorted { lhs, rhs in
            let a = lhs.element.value ?? 0, b = rhs.element.value ?? 0
            return a != b ? a > b : lhs.offset < rhs.offset
        }.map(\.element)
        var standings: [Standing] = []
        for (index, entry) in sorted.enumerated() {
            let value = entry.value ?? 0
            let rank: Int
            if let previous = standings.last, previous.value == value {
                rank = previous.rank
            } else {
                rank = index + 1
            }
            standings.append(Standing(id: entry.id, name: entry.isMe ? nil : entry.name, username: entry.username, value: value,
                                      isMe: entry.isMe, rank: rank, avatarURL: entry.avatarURL))
        }
        return ChallengeSummary(challenge: challenge, myValue: mine, progress: progress, status: status,
                                daysLeft: ChallengeRules.daysLeft(challenge, today: today, context: context),
                                standings: standings,
                                waitingCount: shared?.filter { !$0.hasJoined && !$0.isMe }.count ?? 0,
                                joinedCount: shared?.filter { $0.hasJoined }.count ?? 1)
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

    /// Noté avant l'envoi : deux écrans ouverts n'envoient pas deux fois le même défi.
    func markSent(id: String, _ isSent: Bool) {
        save(challenges.map { challenge in
            guard challenge.id == id else { return challenge }
            var copy = challenge
            copy.isSent = isSent
            return copy
        })
    }

    private func save(_ list: [SocialChallenge]) {
        store.saveData(try? JSONEncoder().encode(list))
    }
}

// MARK: Modèle de l'écran

@MainActor
@Observable
public final class SocialChallengesModel {
    public private(set) var sessions: Loadable<[WorkoutSession]> = .idle
    public private(set) var challenges: [SocialChallenge] = []
    /// Vrai si le serveur garde les défis de ce compte (dernière réponse connue).
    public private(set) var isShared = false
    /// La dernière liste vient du cache (hors ligne).
    public private(set) var isStale = false
    /// Première réponse en route : ni liste, ni « aucun défi » à montrer.
    public private(set) var isLoadingFirst = true
    public var writeError: APIError?

    private let context: FadioContext
    private let book: SocialChallengeBook
    private var shared: [SocialChallenge] = []

    /// Un geste fait ici, pas encore visible dans la réponse du serveur.
    private enum Answer { case joined, removed }
    private var answers: [String: (answer: Answer, writeID: UUID?)] = [:]

    public init(context: FadioContext, book: SocialChallengeBook) {
        self.context = context
        self.book = book
        refreshList()
    }

    /// Les invitations d'abord, puis les défis en cours (fin la plus proche), à venir, et finis.
    public var summaries: [ChallengeSummary] {
        let today = context.today
        let done = sessions.value ?? []
        return challenges.map { ChallengeSummary.make($0, sessions: done, today: today, context: context) }
            .sorted { lhs, rhs in
                let a = Self.order(lhs), b = Self.order(rhs)
                if a != b { return a < b }
                return lhs.challenge.end < rhs.challenge.end
            }
    }

    static func order(_ summary: ChallengeSummary) -> Int {
        if summary.isInvitation { return -1 }
        switch summary.status {
        case .active: return 0
        case .completed: return 1
        case .upcoming: return 2
        case .ended: return 3
        }
    }

    /// Les défis du serveur, puis l'envoi de ceux qui n'attendent que lui.
    public func load(label: String? = nil) async {
        refreshList()
        // Relevé avant la lecture : un envoi encore en route n'y serait pas visible.
        let sent = Set(answers.values.compactMap { $0.writeID })
        let settled = sent.subtracting(await context.writer.pendingIDs())
        let result: Loadable<ChallengeListResponse> = await context.reader.load(Endpoints.challenges(), previous: .idle)
        if case .loaded(let response, let stale) = result {
            shared = response.challenges.compactMap { SocialChallenge($0) }
            isShared = response.isConfigured
            isStale = stale
            if !stale {
                answers = answers.filter { item in
                    guard let writeID = item.value.writeID else { return true }
                    return !settled.contains(writeID)
                }
                let known = Set(shared.map { $0.id.lowercased() })
                for challenge in book.challenges where known.contains(challenge.id.lowercased()) { book.remove(id: challenge.id) }
                if response.isConfigured { await sendWaiting(label: label) }
            }
        } else {
            // Hors ligne sans rien en mémoire, ou serveur qui ne connaît pas encore les défis.
            isStale = false
        }
        isLoadingFirst = false
        refreshList()
        await loadSessions()
    }

    /// Les défis encore ouverts créés ici partent avec leurs invitations, une seule fois.
    private func sendWaiting(label: String?) async {
        for challenge in book.challenges where challenge.isSent != true && challenge.end >= context.today {
            book.markSent(id: challenge.id, true)
            let input = ChallengeInput(id: challenge.id.lowercased(), metric: challenge.metric.rawValue, period: challenge.period.rawValue,
                                       target: challenge.target, start: challenge.start.rawValue, friendIds: challenge.invitedFriendIDs)
            do {
                try await context.writer.enqueue(try Endpoints.createChallenge(input), label: label)
            } catch {
                book.markSent(id: challenge.id, false)
            }
        }
    }

    /// Mes séances terminées, seulement pour les défis qui ne sont encore que sur cet iPhone.
    private func loadSessions() async {
        let today = context.today
        let local = challenges.filter { $0.share == nil }
        guard let from = local.map(\.start).min(), let last = local.map(\.end).max(), from <= min(last, today) else {
            sessions = .loaded([], isStale: false)
            return
        }
        sessions.startLoading()
        let query = WorkoutSessionQuery(status: .completed, from: from, to: min(last, today), limit: WorkoutSessionQuery.maximumLimit)
        let result: Loadable<WorkoutSessionPage> = await context.reader.load(Endpoints.workoutSessions(query), previous: .idle)
        switch result {
        case .loaded(let page, let stale): sessions = .loaded(page.sessions, isStale: stale)
        case .failed(let error, _): sessions = .failed(error, previous: sessions.value)
        default: break
        }
    }

    /// Crée un défi sur la semaine ou le mois en cours. Il part au prochain `load()`.
    @discardableResult
    public func create(metric: ChallengeMetric, period: ChallengePeriod, target: Double, friendIDs: [String],
                       id: String = UUID().uuidString.lowercased()) -> SocialChallenge {
        let range = ChallengeRules.range(period, containing: context.today, context: context)
        let bounds = ChallengeTemplate.bounds(for: metric, period: period)
        let clamped = min(max(target, bounds.lowerBound), bounds.upperBound)
        let challenge = SocialChallenge(id: id, metric: metric, period: period, target: clamped,
                                        start: range.start, end: range.end, invitedFriendIDs: friendIDs)
        book.add(challenge)
        refreshList()
        return challenge
    }

    /// Rejoindre une invitation, ou la refuser.
    public func answer(_ challenge: SocialChallenge, accept: Bool, label: String? = nil) async {
        await write(accept ? .joined : .removed, on: challenge.id, Endpoints.answerChallenge(id: challenge.id, accept: accept), label: label)
    }

    /// Supprime mon défi, ou quitte celui d'un ami.
    public func remove(_ challenge: SocialChallenge, label: String? = nil) async {
        if let share = challenge.share {
            let request = share.isOwner ? Endpoints.deleteChallenge(id: challenge.id) : Endpoints.answerChallenge(id: challenge.id, accept: false)
            await write(.removed, on: challenge.id, request, label: label)
            return
        }
        book.remove(id: challenge.id)
        refreshList()
        // Son envoi est peut-être en route : la suppression le suit dans la file.
        if challenge.isSent == true {
            await write(.removed, on: challenge.id, Endpoints.deleteChallenge(id: challenge.id.lowercased()), label: label)
        }
    }

    private func write(_ answer: Answer, on id: String, _ request: APIRequest, label: String?) async {
        let key = id.lowercased()
        answers[key] = (answer, nil)
        refreshList()
        do {
            let write = try await context.writer.enqueue(request, label: label)
            answers[key] = (answer, write.id)
        } catch {
            answers[key] = nil
            writeError = error.socialAPIError
        }
        refreshList()
    }

    private func refreshList() {
        let known = Set(shared.map { $0.id.lowercased() })
        let today = context.today
        challenges = (shared + book.challenges.filter { !known.contains($0.id.lowercased()) }).compactMap { challenge -> SocialChallenge? in
            var challenge = challenge
            switch answers[challenge.id.lowercased()]?.answer {
            case .removed: return nil
            case .joined: challenge = Self.joined(challenge)
            case nil: break
            }
            // Une invitation passée n'appelle plus de réponse.
            if challenge.share?.isInvitation == true, challenge.end < today { return nil }
            return challenge
        }
    }

    /// L'invitation acceptée, en attendant ma vraie valeur du serveur.
    private static func joined(_ challenge: SocialChallenge) -> SocialChallenge {
        var challenge = challenge
        guard var share = challenge.share, share.isInvitation else { return challenge }
        share.isInvitation = false
        share.participants = share.participants.map { participant in
            var participant = participant
            if participant.isMe {
                participant.hasJoined = true
                participant.value = participant.value ?? 0
            }
            return participant
        }
        challenge.share = share
        return challenge
    }
}
