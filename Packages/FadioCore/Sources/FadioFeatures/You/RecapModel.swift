import Foundation
import Observation

// Le modèle de « Mes stats » : la période choisie, son chargement (journal et séances) et ce qui manque.

enum RecapLoader {
    /// Filet de sécurité : 20 pages de 100 séances, soit plus de cinq par jour sur une année.
    static let maxPages = 20

    static func query(for period: RecapPeriod) -> WorkoutSessionQuery {
        WorkoutSessionQuery(view: .summary, from: period.start, to: period.end, limit: WorkoutSessionQuery.maximumLimit)
    }

    /// Toutes les séances de la période, page après page. Une page qui manque fait échouer la lecture :
    /// un total partiel serait faux sans le dire.
    static func sessions(for period: RecapPeriod, reader: CachingReader) async -> Loadable<[RecapSession]> {
        var query = Self.query(for: period)
        var list: [RecapSession] = []
        var seen: Set<String> = []
        var cursors: Set<String> = []
        var stale = false
        for _ in 0..<maxPages {
            let page: Loadable<RecapSessionPage> = await reader.load(Endpoints.workoutSessions(query), previous: .idle)
            guard case .loaded(let value, let isStale) = page else {
                return .failed(page.error ?? APIError(kind: .transport, detail: "recap"), previous: nil)
            }
            stale = stale || isStale
            for session in value.sessions {
                // Une séance ajoutée pendant la lecture peut revenir sur deux pages.
                if let id = session.id, !seen.insert(id).inserted { continue }
                list.append(session)
            }
            guard let cursor = value.nextCursor, !cursor.isEmpty, cursors.insert(cursor).inserted else {
                return .loaded(list, isStale: stale)
            }
            query = query.next(cursor: cursor)
        }
        return .failed(APIError(kind: .transport, detail: "recap"), previous: nil)
    }
}

/// Ce qui n'a pas pu être lu : le récap reste utile avec l'autre source, à condition de le dire.
public enum RecapMissingSource: Equatable, Sendable {
    case sessions
    case journal
}

@MainActor
@Observable
public final class RecapModel {
    public private(set) var period: RecapPeriod
    public private(set) var state: Loadable<RecapStats> = .idle
    public private(set) var missing: RecapMissingSource?

    /// Les périodes déjà vues : on y revient sans attendre, puis elles se mettent à jour.
    @ObservationIgnored private var seen: [RecapPeriod: (stats: RecapStats, missing: RecapMissingSource?)] = [:]
    @ObservationIgnored private var request = 0
    private let context: FadioContext

    public init(context: FadioContext, period: RecapPeriod? = nil) {
        self.context = context
        self.period = period ?? RecapPeriod.initial(today: context.today)
    }

    public var today: DayKey { context.today }
    public var isCurrent: Bool { period.isCurrent(today: today) }
    public var canGoNext: Bool { period.next(today: today) != nil }
    public var elapsedDays: Int { period.elapsedDays(today: today) }

    // MARK: Changer de période (la vue relance `load()`)

    public func select(_ kind: ShareRecapPeriod) {
        guard kind != period.kind else { return }
        show(period.switched(to: kind, today: today))
    }

    public func goPrevious() { show(period.shifted(by: -1)) }

    public func goNext() {
        guard let next = period.next(today: today) else { return }
        show(next)
    }

    public func goCurrent() { show(RecapPeriod(period.kind, containing: today)) }

    private func show(_ next: RecapPeriod) {
        guard next != period else { return }
        period = next
        // La réponse de l'ancienne période, si elle arrive encore, est ignorée.
        request += 1
        let known = seen[next]
        missing = known?.missing
        state = .loading(previous: known?.stats)
    }

    // MARK: Chargement

    public func load() async {
        request += 1
        let token = request
        let period = self.period
        let reader = context.reader
        state.startLoading()
        async let entriesResult: Loadable<LenientList<DayEntry>> = reader.load(
            Endpoints.entries(from: period.start, to: period.end), previous: .idle)
        async let sessionsResult: Loadable<[RecapSession]> = RecapLoader.sessions(for: period, reader: reader)
        let (entries, sessions) = await (entriesResult, sessionsResult)
        guard token == request, !Task.isCancelled else { return }

        guard entries.value != nil || sessions.value != nil else {
            let error = entries.error ?? sessions.error ?? APIError(kind: .transport, detail: "recap")
            state = .failed(error, previous: state.value)
            return
        }
        let stats = RecapBuilder.build(period: period, entries: entries.value?.items ?? [], sessions: sessions.value ?? [])
        if sessions.value == nil {
            missing = .sessions
        } else {
            missing = entries.value == nil ? .journal : nil
        }
        seen[period] = (stats: stats, missing: missing)
        state = .loaded(stats, isStale: entries.isStale || sessions.isStale)
    }
}
