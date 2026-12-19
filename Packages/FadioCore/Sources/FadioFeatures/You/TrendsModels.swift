import Foundation
import Observation

/// Une pesée.
public struct ProfileWeightPoint: Equatable, Identifiable, Sendable {
    public var day: DayKey
    public var kg: Double
    public var bodyFatPercent: Double?
    public var waistCm: Double?
    public var id: String { day.rawValue }
}

public enum WeightSeries {
    /// Les pesées enregistrées, du plus ancien au plus récent (une par jour). Aucune moyenne n'est
    /// calculée ici : l'API n'en fournit pas, on montre les points bruts.
    public static func points(from entries: [DayEntry]) -> [ProfileWeightPoint] {
        var byDay: [DayKey: ProfileWeightPoint] = [:]
        for entry in entries {
            guard let day = entry.day, let kg = entry.weight, kg > 0 else { continue }
            byDay[day] = ProfileWeightPoint(day: day, kg: kg, bodyFatPercent: entry.bodyFatPercent, waistCm: entry.waistCm)
        }
        return byDay.values.sorted { $0.day < $1.day }
    }
}

/// Le nombre de séances terminées d'une semaine (lundi → dimanche, fuseau du profil).
public struct WeekCount: Equatable, Identifiable, Sendable {
    public var weekStart: DayKey
    public var count: Int
    public var id: String { weekStart.rawValue }
}

public enum WeeklyWorkouts {
    /// Compte les séances terminées par semaine sur les `weeks` dernières semaines (semaines vides comprises).
    public static func counts(_ sessions: [WorkoutSession], weeks: Int, context: FadioContext) -> [WeekCount] {
        let thisWeek = context.weekStart(containing: context.today)
        let starts = (0..<max(weeks, 1)).reversed().map { thisWeek.adding(days: -7 * $0) }
        var counts = Dictionary(uniqueKeysWithValues: starts.map { ($0, 0) })
        for session in sessions {
            if let status = session.status, status != WorkoutStatus.completed.rawValue { continue }
            guard let day = session.entryDate.flatMap({ DayKey(String($0.prefix(10))) })
                ?? SocialTime.day(session.finishedAt ?? session.completedAt ?? session.startedAt, in: context) else { continue }
            let start = context.weekStart(containing: day)
            if counts[start] != nil { counts[start]! += 1 }
        }
        return starts.map { WeekCount(weekStart: $0, count: counts[$0] ?? 0) }
    }
}

/// L'historique du poids et des mensurations, sur une période choisie.
@MainActor
@Observable
public final class WeightHistoryModel {
    public enum Range: Int, CaseIterable, Sendable {
        case month = 30, quarter = 90, year = 365
    }

    public private(set) var state: Loadable<[ProfileWeightPoint]> = .idle
    public var range: Range = .quarter
    private let context: FadioContext

    public init(context: FadioContext) {
        self.context = context
    }

    public func load() async {
        state.startLoading()
        let today = context.today
        let request = Endpoints.entries(from: today.adding(days: -(range.rawValue - 1)), to: today)
        let result: Loadable<LenientList<DayEntry>> = await context.reader.load(request, previous: .idle)
        switch result {
        case .loaded(let list, let stale): state = .loaded(WeightSeries.points(from: list.items), isStale: stale)
        case .failed(let error, _): state = .failed(error, previous: state.value)
        default: break
        }
    }

    /// Écart entre la première et la dernière pesée de la période (valeurs enregistrées, pas une tendance).
    public var change: Double? {
        guard let points = state.value, let first = points.first, let last = points.last, points.count > 1 else { return nil }
        return last.kg - first.kg
    }
}
