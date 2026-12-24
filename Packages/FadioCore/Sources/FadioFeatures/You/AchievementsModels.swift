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
                known.tier = known.tier ?? badge.tier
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

/// Un déblocage, et combien de fois il est revenu (« 3 séances cette semaine » × 4).
public struct UnlockGroup: Equatable, Identifiable, Sendable {
    /// Le plus récent.
    public var unlock: BadgeUnlock
    public var count: Int
    public var id: String { unlock.id }

    /// Réunit les objectifs et badges de même nom, dans l'ordre du serveur (les plus récents d'abord).
    /// Les niveaux restent un par un : chacun est différent.
    public static func grouping(_ unlocks: [BadgeUnlock]) -> [UnlockGroup] {
        var groups: [UnlockGroup] = []
        var index: [String: Int] = [:]
        for unlock in unlocks {
            let key: String?
            switch unlock.content {
            case .objective(let title): key = title.map { "objective-" + $0.lowercased() }
            case .badge(let name): key = name.map { "badge-" + $0.lowercased() }
            case .levelUp: key = nil
            }
            if let key, let known = index[key] {
                groups[known].count += 1
            } else {
                if let key { index[key] = groups.count }
                groups.append(UnlockGroup(unlock: unlock, count: 1))
            }
        }
        return groups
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

    public var unlockedCount: Int { unlocked.count }
    public var unlocked: [Badge] { (state.value ?? []).filter(\.isUnlocked) }
    /// Encore à gagner, et dont on dit comment.
    public var locked: [Badge] { (state.value ?? []).filter { !$0.isUnlocked && !$0.isSecret } }
    public var mysteries: [Badge] { (state.value ?? []).filter(\.isMystery) }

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
