import Foundation

/// Ce que lit le widget Poids : les pesées des 30 derniers jours et le poids visé.
public struct WeightWidgetSnapshot: Codable, Equatable, Sendable {
    public static let fileName = "weight-widget.json"
    public static let days = 30

    public var points: [WeightPoint]
    public var targetKg: Double?
    public var timeZoneID: String

    public init(points: [WeightPoint], targetKg: Double? = nil, timeZoneID: String) {
        self.points = points
        self.targetKg = targetKg
        self.timeZoneID = timeZoneID
    }

    public static func file(in directory: URL) -> SurfaceFile<WeightWidgetSnapshot> {
        SurfaceFile(directory: directory, name: fileName)
    }

    public static func firstDay(endingOn day: DayKey) -> DayKey { day.adding(days: -(days - 1)) }

    /// La pesée d'un jour, notée tout de suite (sans relire le mois).
    public func setting(_ kg: Double, on day: DayKey) -> WeightWidgetSnapshot {
        guard kg > 0 else { return self }
        var copy = self
        copy.points.removeAll { $0.day == day }
        copy.points.append(WeightPoint(day: day, kg: kg))
        copy.points.sort { $0.day < $1.day }
        return copy
    }

    /// Les pesées à montrer à cette date.
    public func visible(at date: Date) -> [WeightPoint] {
        let today = DayKey(date: date, timeZone: TimeZone(identifier: timeZoneID) ?? .current)
        let start = Self.firstDay(endingOn: today)
        return points.filter { $0.day >= start && $0.day <= today }
    }

    public struct Change: Equatable, Sendable {
        public var kg: Double
        /// Le nombre de jours entre la première et la dernière pesée : « −1,2 kg en 26 jours ».
        public var days: Int
    }

    /// L'évolution lissée (droite de tendance) : une pesée isolée, un soir salé, ne la fait pas sauter.
    public func change(at date: Date) -> Change? {
        let shown = visible(at: date)
        guard let first = shown.first, let last = shown.last,
              let trend = WeightTrend.compute(points: shown, endingAt: last.day, window: Self.days) else { return nil }
        return Change(kg: trend.value(on: last.day) - trend.value(on: first.day), days: TodayDays.between(first.day, last.day))
    }
}

/// Ce que lit le widget Semaine sport.
public struct SportWeekSnapshot: Codable, Equatable, Sendable {
    public struct Day: Codable, Equatable, Identifiable, Sendable {
        public var day: DayKey
        public var done: Int
        public var planned: Int

        public var id: DayKey { day }

        public init(day: DayKey, done: Int = 0, planned: Int = 0) {
            self.day = day
            self.done = done
            self.planned = planned
        }
    }

    public static let fileName = "sport-week.json"

    public var weekStart: DayKey
    public var days: [Day]
    /// Semaines d'affilée avec au moins une séance, celle-ci comprise dès sa première séance.
    public var streakWeeks: Int
    public var timeZoneID: String

    public init(weekStart: DayKey, days: [Day], streakWeeks: Int, timeZoneID: String) {
        self.weekStart = weekStart
        self.days = days
        self.streakWeeks = streakWeeks
        self.timeZoneID = timeZoneID
    }

    public static func file(in directory: URL) -> SurfaceFile<SportWeekSnapshot> {
        SurfaceFile(directory: directory, name: fileName)
    }

    public var doneCount: Int { days.reduce(0) { $0 + $1.done } }
    /// Faites et encore prévues.
    public var totalCount: Int { days.reduce(0) { $0 + $1.done + $1.planned } }

    /// `week` : les séances de la semaine ; `completed` : les séances faites des derniers mois, pour la série.
    public init(week: [WorkoutSession], completed: [WorkoutSession], today: DayKey, timeZone: TimeZone) {
        let start = today.weekStart
        let days = (0..<7).map { offset in
            let day = start.adding(days: offset)
            let sessions = week.filter { $0.entryDay == day }
            return Day(day: day, done: sessions.filter { $0.statusValue == .completed }.count,
                       // Une séance prévue un jour passé n'aura plus lieu ce jour-là : elle ne compte plus.
                       planned: day < today ? 0 : sessions.filter { $0.statusValue == .planned || $0.statusValue == .inProgress }.count)
        }
        let active = Set((completed + week).filter { $0.statusValue == .completed }.compactMap { $0.entryDay?.weekStart })
        self.init(weekStart: start, days: days, streakWeeks: Self.streak(activeWeeks: active, current: start), timeZoneID: timeZone.identifier)
    }

    static func streak(activeWeeks: Set<DayKey>, current: DayKey) -> Int {
        // La semaine en cours sans séance ne casse pas encore la série.
        var week = activeWeeks.contains(current) ? current : current.adding(days: -7)
        var count = 0
        while activeWeeks.contains(week) {
            count += 1
            week = week.adding(days: -7)
        }
        return count
    }

    public func today(at date: Date) -> DayKey {
        DayKey(date: date, timeZone: TimeZone(identifier: timeZoneID) ?? .current)
    }

    /// La semaine à cette date : une nouvelle semaine commence vide, même si l'app n'a pas été ouverte.
    public func current(at date: Date) -> SportWeekSnapshot {
        let currentDay = today(at: date)
        let start = currentDay.weekStart
        guard start != weekStart else {
            var copy = self
            for index in copy.days.indices where copy.days[index].day < currentDay { copy.days[index].planned = 0 }
            return copy
        }
        let keepsStreak = start == weekStart.adding(days: 7) && doneCount > 0
        return SportWeekSnapshot(weekStart: start, days: (0..<7).map { Day(day: start.adding(days: $0)) },
                                 streakWeeks: keepsStreak ? streakWeeks : 0, timeZoneID: timeZoneID)
    }
}

/// Lit ce qu'il faut aux widgets Repas rapide, Poids et Semaine sport.
public enum TrendWidgetLoader {
    /// Le serveur rend 100 séances au plus par page : de quoi couvrir plusieurs mois.
    static let historyLimit = 100

    /// Nil si ni l'API ni le cache ne répondent.
    public static func quickFoods(context: FadioContext) async -> [QuickFood]? {
        let list: Fresh<LenientList<FoodHistoryItem>>? = try? await context.reader.fetch(Endpoints.foodHistory(sort: .frequent, limit: 30))
        return list.map { QuickFoodsSnapshot.foods(from: $0.value.items) }
    }

    public static func weight(context: FadioContext, targetKg: Double?) async -> WeightWidgetSnapshot? {
        let today = context.today
        let request = Endpoints.entries(from: WeightWidgetSnapshot.firstDay(endingOn: today), to: today)
        guard let list: Fresh<LenientList<DayEntry>> = try? await context.reader.fetch(request) else { return nil }
        return WeightWidgetSnapshot(points: WeightPoint.from(entries: list.value.items), targetKg: targetKg,
                                    timeZoneID: context.timeZone().identifier)
    }

    public static func sportWeek(context: FadioContext) async -> SportWeekSnapshot? {
        let today = context.today
        let start = today.weekStart
        let weekQuery = WorkoutSessionQuery(view: .summary, from: start, to: start.adding(days: 6), limit: 50)
        let doneQuery = WorkoutSessionQuery(view: .summary, status: .completed, limit: historyLimit)
        guard let week: Fresh<WorkoutSessionPage> = try? await context.reader.fetch(Endpoints.workoutSessions(weekQuery)) else { return nil }
        let done: Fresh<WorkoutSessionPage>? = try? await context.reader.fetch(Endpoints.workoutSessions(doneQuery))
        return SportWeekSnapshot(week: week.value.sessions, completed: done?.value.sessions ?? [], today: today, timeZone: context.timeZone())
    }
}
