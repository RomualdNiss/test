import Foundation
import Observation

public enum BadgeMerge {
    /// Le catalogue complété par mes badges : débloqués d'abord (plus récent en tête), puis les autres
    /// (les plus avancés d'abord, selon l'avancement donné par le serveur).
    public static func merge(catalog: [Badge], mine: [Badge]) -> [Badge] {
        var byID: [String: Badge] = [:]
        var order: [String] = []
        for badge in catalog where byID[badge.id] == nil {
            byID[badge.id] = badge
            order.append(badge.id)
        }
        for badge in mine {
            if var known = byID[badge.id] {
                known.unlockedAt = badge.unlockedAt ?? known.unlockedAt
                known.progress = badge.progress ?? known.progress
                known.name = known.name ?? badge.name
                known.description = known.description ?? badge.description
                known.icon = known.icon ?? badge.icon
                byID[badge.id] = known
            } else {
                byID[badge.id] = badge
                order.append(badge.id)
            }
        }
        let all = order.compactMap { byID[$0] }
        let unlocked = all.filter(\.isUnlocked).sorted { (SocialTime.date($0.unlockedAt) ?? .distantPast) > (SocialTime.date($1.unlockedAt) ?? .distantPast) }
        let locked = all.filter { !$0.isUnlocked }.enumerated().sorted { lhs, rhs in
            let a = lhs.element.progress ?? -1, b = rhs.element.progress ?? -1
            return a != b ? a > b : lhs.offset < rhs.offset
        }.map(\.element)
        return unlocked + locked
    }
}

@MainActor
@Observable
public final class BadgesModel {
    public private(set) var state: Loadable<[Badge]> = .idle
    private let context: FadioContext

    public init(context: FadioContext) {
        self.context = context
    }

    public var unlockedCount: Int { (state.value ?? []).filter(\.isUnlocked).count }

    public func load() async {
        state.startLoading()
        let reader = context.reader
        async let catalog: Loadable<LooseList<Badge>> = reader.load(Endpoints.badgeCatalog(), previous: .idle)
        async let mine: Loadable<LooseList<Badge>> = reader.load(Endpoints.myBadges(), previous: .idle)
        let (c, m) = await (catalog, mine)
        if let error = c.error ?? m.error, c.value == nil || m.value == nil {
            state = .failed(error, previous: state.value)
            return
        }
        state = .loaded(BadgeMerge.merge(catalog: c.value?.items ?? [], mine: m.value?.items ?? []), isStale: c.isStale || m.isStale)
    }
}

/// Une ligne de classement avec son rang affiché.
public struct RankedEntry: Equatable, Identifiable, Sendable {
    public var rank: Int
    public var entry: LeaderboardEntry
    public var id: String { entry.id }
}

public enum LeaderboardOrdering {
    /// Le rang du serveur quand il le donne ; sinon la valeur décroissante (ex æquo : même rang).
    public static func ranked(_ entries: [LeaderboardEntry]) -> [RankedEntry] {
        if !entries.isEmpty, entries.allSatisfy({ $0.rank != nil }) {
            return entries.sorted { $0.rank! < $1.rank! }.map { RankedEntry(rank: $0.rank!, entry: $0) }
        }
        let sorted = entries.enumerated().sorted { lhs, rhs in
            let a = lhs.element.value ?? -.infinity, b = rhs.element.value ?? -.infinity
            return a != b ? a > b : lhs.offset < rhs.offset
        }.map(\.element)
        var result: [RankedEntry] = []
        for (index, entry) in sorted.enumerated() {
            if let previous = result.last, previous.entry.value == entry.value, entry.value != nil {
                result.append(RankedEntry(rank: previous.rank, entry: entry))
            } else {
                result.append(RankedEntry(rank: index + 1, entry: entry))
            }
        }
        return result
    }
}

@MainActor
@Observable
public final class LeaderboardModel {
    public private(set) var state: Loadable<[RankedEntry]> = .idle
    /// La période, en jours (paramètre `days`).
    public var days: Int = 7
    public static let periods = [7, 30, 90]

    private let context: FadioContext
    private let currentUserID: String?

    public init(context: FadioContext, currentUserID: String?) {
        self.context = context
        self.currentUserID = currentUserID
    }

    public func isMe(_ ranked: RankedEntry) -> Bool {
        ranked.entry.isMe || (currentUserID != nil && ranked.entry.user?.id == currentUserID)
    }

    public func load() async {
        state.startLoading()
        let result: Loadable<LooseList<LeaderboardEntry>> = await context.reader.load(Endpoints.leaderboard(days: days), previous: .idle)
        switch result {
        case .loaded(let list, let stale): state = .loaded(LeaderboardOrdering.ranked(list.items), isStale: stale)
        case .failed(let error, _): state = .failed(error, previous: state.value)
        default: break
        }
    }
}

/// Un objectif créé ici, pas encore confirmé par le serveur.
public struct PendingObjective: Equatable, Identifiable, Sendable {
    public var id: UUID
    public var body: CreateObjectiveBody
}

@MainActor
@Observable
public final class ObjectivesModel {
    public private(set) var state: Loadable<[PerformanceObjective]> = .idle
    public private(set) var pending: [PendingObjective] = []
    public var writeError: APIError?

    private let context: FadioContext

    public init(context: FadioContext) {
        self.context = context
    }

    public var objectives: [PerformanceObjective] { state.value ?? [] }
    public var active: [PerformanceObjective] { objectives.filter { !$0.isCompleted } }
    public var completed: [PerformanceObjective] { objectives.filter(\.isCompleted) }

    public func load() async {
        state.startLoading()
        let result: Loadable<LooseList<PerformanceObjective>> = await context.reader.load(Endpoints.objectives(), previous: .idle)
        switch result {
        case .loaded(let list, let stale):
            state = .loaded(list.items, isStale: stale)
            // Un objectif en attente disparaît quand le serveur rend le même titre.
            pending.removeAll { local in list.items.contains { $0.title == local.body.title && $0.metric == local.body.metric.rawValue } }
        case .failed(let error, _):
            state = .failed(error, previous: state.value)
        default:
            break
        }
    }

    @discardableResult
    public func create(_ body: CreateObjectiveBody, label: String? = nil) async -> Bool {
        guard body.isValid else { return false }
        do {
            let write = try await context.writer.enqueue(try Endpoints.createObjective(body), label: label)
            pending.append(PendingObjective(id: write.id, body: body))
            return true
        } catch {
            writeError = error.socialAPIError
            return false
        }
    }

    public func delete(_ objective: PerformanceObjective, label: String? = nil) async {
        let previous = state
        state.socialModify { $0.removeAll { $0.id == objective.id } }
        do {
            try await context.writer.enqueue(Endpoints.deleteObjective(id: objective.id), label: label)
        } catch {
            state = previous
            writeError = error.socialAPIError
        }
    }

    /// Avancement (0…1) d'après les valeurs du serveur, pour une jauge ; nil si inconnu.
    public static func progress(of objective: PerformanceObjective) -> Double? {
        guard let current = objective.current, let target = objective.target, target > 0 else { return nil }
        return min(max(current / target, 0), 1)
    }
}
