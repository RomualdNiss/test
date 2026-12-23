import Foundation

// Agrégats de « Mes stats », les mêmes que l'app web (src/lib/recapStats.js) :
// - les séances portent la durée, le tonnage, la distance et les séries ;
// - le journal porte les pas, les repas et le poids, et prend le relais pour une séance notée à la main.
// Jour par jour, la séance fait foi quand elle existe : compter les deux doublerait la dépense.
// Une donnée absente reste inconnue (nil), jamais 0.

// MARK: Séance résumée

/// Un résumé de séance avec ses totaux calculés par l'API (`GET /workouts/sessions?view=summary`).
public struct RecapSession: Decodable, Equatable, Sendable {
    public var id: String?
    public var name: String?
    public var day: DayKey?
    public var status: String?
    public var calories: Double?
    public var durationMin: Double?
    public var volumeKg: Double?
    public var distanceKm: Double?
    public var sets: Double?
    public var reps: Double?
    /// Records battus pendant la séance.
    public var records: Double?
    public var averageHeartRate: Double?
    public var maxHeartRate: Double?

    public init(id: String? = nil, name: String? = nil, day: DayKey? = nil, status: String? = nil) {
        self.id = id
        self.name = name
        self.day = day
        self.status = status
    }

    private enum Key: String, CodingKey {
        case id, name, entryDate, status, durationSec, energy, totals, stats
        case activeCalories, caloriesBurned, durationMin, volumeKg, distanceKm, sets, reps, avgHr, maxHr, prCount
    }

    public init(from decoder: Decoder) throws {
        let root = try decoder.container(keyedBy: Key.self)
        let totals = try? root.nestedContainer(keyedBy: Key.self, forKey: .totals)
        let stats = try? root.nestedContainer(keyedBy: Key.self, forKey: .stats)
        let energy = try? root.nestedContainer(keyedBy: Key.self, forKey: .energy)
        func number(_ container: KeyedDecodingContainer<Key>?, _ key: Key) -> Double? {
            guard let container else { return nil }
            if let value = try? container.decode(Double.self, forKey: key) { return value.isFinite ? value : nil }
            guard let text = try? container.decode(String.self, forKey: key), let value = Double(text), value.isFinite else { return nil }
            return value
        }
        id = (try? root.decode(FlexibleID.self, forKey: .id))?.rawValue
        name = try? root.decode(String.self, forKey: .name)
        day = (try? root.decode(String.self, forKey: .entryDate)).flatMap { DayKey(String($0.prefix(10))) }
        status = try? root.decode(String.self, forKey: .status)
        calories = number(totals, .caloriesBurned) ?? number(energy, .activeCalories)
        durationMin = number(totals, .durationMin) ?? number(root, .durationSec).map { $0 / 60 }
        volumeKg = number(totals, .volumeKg)
        distanceKm = number(totals, .distanceKm)
        sets = number(totals, .sets)
        reps = number(totals, .reps)
        averageHeartRate = number(totals, .avgHr)
        maxHeartRate = number(totals, .maxHr)
        records = number(stats, .prCount)
    }

    /// Une séance prévue ou annulée ne compte pas (même règle que le web).
    public var isDone: Bool {
        let value = (status ?? "completed").lowercased()
        return value != WorkoutStatus.planned.rawValue && value != WorkoutStatus.cancelled.rawValue
    }
}

/// Une page de résumés de séances. Une séance illisible est ignorée, pas toute la page.
struct RecapSessionPage: Decodable, Sendable {
    let sessions: [RecapSession]
    let nextCursor: String?

    private enum Key: String, CodingKey { case sessions, hasMore, nextCursor }
    private struct Lenient: Decodable {
        let value: RecapSession?
        init(from decoder: Decoder) throws { value = try? RecapSession(from: decoder) }
    }

    init(from decoder: Decoder) throws {
        let root = try decoder.container(keyedBy: Key.self)
        sessions = try root.decode([Lenient].self, forKey: .sessions).compactMap(\.value)
        let cursor = try? root.decode(String.self, forKey: .nextCursor)
        let hasMore = (try? root.decode(Bool.self, forKey: .hasMore)) ?? (cursor != nil)
        nextCursor = hasMore ? cursor : nil
    }
}

// MARK: Un jour

/// Le remplissage d'une case du calendrier : une échelle de lisibilité, pas une mesure.
public enum RecapIntensity: Int, Comparable, Sendable {
    case none = 0
    /// Une journée notée ou de repos, sans séance.
    case logged = 1
    case one = 2
    case several = 3

    public static func < (lhs: RecapIntensity, rhs: RecapIntensity) -> Bool { lhs.rawValue < rhs.rawValue }
}

/// Un jour du récap. Chaque mesure est nil tant qu'elle n'a pas été notée.
public struct RecapDay: Equatable, Identifiable, Sendable {
    public let day: DayKey
    public var sessionCount = 0
    public var sessionNames: [String] = []
    public var calories: Double?
    public var durationMin: Double?
    public var volumeKg: Double?
    public var distanceKm: Double?
    public var sets: Double?
    public var reps: Double?
    public var records: Double?
    public var averageHeartRates: [Double] = []
    public var maxHeartRate: Double?
    public var steps: Double?
    public var kcalIn: Double?
    public var kcalOut: Double?
    public var protein: Double?
    public var carbs: Double?
    public var fat: Double?
    public var water: Double?
    public var sleepHours: Double?
    public var sleepQuality: Double?
    public var restingHeartRate: Double?
    public var hrv: Double?
    public var soreness: Double?
    public var mood: Double?
    public var weight: Double?
    public var bodyFatPercent: Double?
    public var waistCm: Double?
    public var hasEntry = false
    public var isRest = false
    /// Journée exclue des statistiques : ses séances restent, pas ses autres mesures.
    public var isExcluded = false

    public var id: DayKey { day }

    public init(day: DayKey) {
        self.day = day
    }

    public var intensity: RecapIntensity {
        if sessionCount >= 2 { return .several }
        if sessionCount == 1 { return .one }
        return isRest || hasEntry ? .logged : .none
    }
}

// MARK: Totaux, moyennes, faits marquants

public struct RecapTotals: Equatable, Sendable {
    /// Tous les jours de la période, à venir compris (comme le web).
    public var days = 0
    public var activeDays = 0
    public var sessions = 0
    public var calories: Double?
    public var durationMin: Double?
    public var volumeKg: Double?
    public var distanceKm: Double?
    public var sets: Double?
    public var reps: Double?
    public var records: Double?
    public var steps: Double?
    public var kcalIn: Double?
    public var kcalOut: Double?

    init(_ list: [RecapDay]) {
        days = list.count
        for day in list {
            if day.sessionCount > 0 { activeDays += 1 }
            sessions += day.sessionCount
            RecapMath.add(day.calories, to: &calories)
            RecapMath.add(day.durationMin, to: &durationMin)
            RecapMath.add(day.volumeKg, to: &volumeKg)
            RecapMath.add(day.distanceKm, to: &distanceKm)
            RecapMath.add(day.sets, to: &sets)
            RecapMath.add(day.reps, to: &reps)
            RecapMath.add(day.records, to: &records)
            RecapMath.add(day.steps, to: &steps)
            RecapMath.add(day.kcalIn, to: &kcalIn)
            RecapMath.add(day.kcalOut, to: &kcalOut)
        }
        calories = calories.map(RecapMath.round)
        durationMin = durationMin.map(RecapMath.round)
        volumeKg = volumeKg.map(RecapMath.round)
        distanceKm = distanceKm.map(RecapMath.round1)
        steps = steps.map(RecapMath.round)
        kcalIn = kcalIn.map(RecapMath.round)
        kcalOut = kcalOut.map(RecapMath.round)
    }
}

/// Une moyenne par jour noté, et le nombre de jours qui la portent.
public struct RecapAverage: Equatable, Sendable {
    public var value: Double
    public var days: Int
}

/// Moyennes par jour noté : un jour sans saisie n'est pas un jour à zéro.
public struct RecapAverages: Equatable, Sendable {
    public var kcalIn: RecapAverage?
    public var kcalOut: RecapAverage?
    /// Seulement les jours qui ont à la fois mangé et dépensé.
    public var balance: RecapAverage?
    public var protein: RecapAverage?
    public var carbs: RecapAverage?
    public var fat: RecapAverage?
    public var water: RecapAverage?
    public var sleepHours: RecapAverage?
    public var sleepQuality: RecapAverage?
    public var restingHeartRate: RecapAverage?
    public var hrv: RecapAverage?
    public var soreness: RecapAverage?
    public var mood: RecapAverage?
    public var steps: RecapAverage?

    init(_ list: [RecapDay]) {
        let logged = list.filter { $0.hasEntry && !$0.isExcluded }
        func average(_ pick: (RecapDay) -> Double?) -> RecapAverage? {
            let values = logged.compactMap(pick)
            guard !values.isEmpty else { return nil }
            return RecapAverage(value: values.reduce(0, +) / Double(values.count), days: values.count)
        }
        kcalIn = average { $0.kcalIn }
        kcalOut = average { $0.kcalOut }
        balance = average { day in
            guard let eaten = day.kcalIn, let spent = day.kcalOut else { return nil }
            return eaten - spent
        }
        protein = average { $0.protein }
        carbs = average { $0.carbs }
        fat = average { $0.fat }
        water = average { $0.water }
        sleepHours = average { $0.sleepHours }
        sleepQuality = average { $0.sleepQuality }
        restingHeartRate = average { $0.restingHeartRate }
        hrv = average { $0.hrv }
        soreness = average { $0.soreness }
        mood = average { $0.mood }
        steps = average { $0.steps }
    }
}

public struct RecapNamedCount: Equatable, Sendable {
    public var name: String
    public var count: Int
}

/// La première et la dernière mesure de la période.
public struct RecapSpan: Equatable, Sendable {
    public var start: Double
    public var end: Double
    /// L'écart, arrondi au dixième.
    public var delta: Double { RecapMath.round1(end - start) }

    init?(_ values: [Double]) {
        guard let first = values.first, let last = values.last else { return nil }
        start = first
        end = last
    }
}

public struct RecapHighlights: Equatable, Sendable {
    /// Plus longue suite de jours consécutifs avec une séance.
    public var streak = 0
    /// Le jour le plus dépensier (à égalité, le plus gros volume).
    public var bestDay: DayKey?
    public var bestDayCalories: Double?
    public var sessionsPerWeek: Double = 0
    /// Part des jours actifs, en %.
    public var activeRate: Double = 0
    public var averageSessionMin: Double?
    public var topSessions: [RecapNamedCount] = []
    public var weight: RecapSpan?
    public var bodyFat: RecapSpan?
    public var waist: RecapSpan?
    public var averageHeartRate: Double?
    public var maxHeartRate: Double?
    public var restDays = 0
    public var loggedDays = 0

    init(_ list: [RecapDay], totals: RecapTotals) {
        var run = 0
        var best: RecapDay?
        var names: [String: Int] = [:]
        for day in list {
            for name in day.sessionNames { names[name, default: 0] += 1 }
            guard day.sessionCount > 0 else {
                run = 0
                continue
            }
            run += 1
            streak = max(streak, run)
            guard let current = best else {
                best = day
                continue
            }
            let (kcal, top) = (day.calories ?? 0, current.calories ?? 0)
            if kcal > top || (kcal == top && (day.volumeKg ?? 0) > (current.volumeKg ?? 0)) { best = day }
        }
        bestDay = best?.day
        bestDayCalories = best?.calories.map(RecapMath.round)
        if totals.days > 0 {
            sessionsPerWeek = RecapMath.round1(Double(totals.sessions) / (Double(totals.days) / 7))
            activeRate = RecapMath.round(Double(totals.activeDays) / Double(totals.days) * 100)
        }
        if totals.sessions > 0, let minutes = totals.durationMin {
            averageSessionMin = RecapMath.round(minutes / Double(totals.sessions))
        }
        topSessions = names.map { RecapNamedCount(name: $0.key, count: $0.value) }
            .sorted { $0.count != $1.count ? $0.count > $1.count : $0.name < $1.name }
        topSessions = Array(topSessions.prefix(3))
        weight = RecapSpan(list.compactMap(\.weight))
        bodyFat = RecapSpan(list.compactMap(\.bodyFatPercent))
        waist = RecapSpan(list.compactMap(\.waistCm))
        let rates = list.flatMap(\.averageHeartRates)
        averageHeartRate = rates.isEmpty ? nil : RecapMath.round(rates.reduce(0, +) / Double(rates.count))
        maxHeartRate = list.compactMap(\.maxHeartRate).max().map(RecapMath.round)
        restDays = list.filter(\.isRest).count
        loggedDays = list.filter { $0.hasEntry && !$0.isExcluded }.count
    }
}

/// Une ligne de la grille annuelle : un mois et ses 31 cases (nil pour un jour qui n'existe pas).
public struct RecapMonthRow: Equatable, Identifiable, Sendable {
    public var month: MonthKey
    public var cells: [RecapDay?]
    public var totals: RecapTotals
    public var id: MonthKey { month }
}

// MARK: Le récap

public struct RecapStats: Equatable, Sendable {
    public let period: RecapPeriod
    public let days: [RecapDay]
    public let totals: RecapTotals
    public let averages: RecapAverages
    public let highlights: RecapHighlights
    /// Les douze mois d'une année ; vide sinon.
    public let months: [RecapMonthRow]

    init(period: RecapPeriod, days: [RecapDay]) {
        self.period = period
        self.days = days
        let totals = RecapTotals(days)
        self.totals = totals
        averages = RecapAverages(days)
        highlights = RecapHighlights(days, totals: totals)
        months = period.kind == .year ? Self.monthRows(days) : []
    }

    /// Faux quand il n'y a rien à résumer (même règle que le web).
    public var hasData: Bool { totals.sessions > 0 || totals.kcalIn != nil || totals.steps != nil }

    /// Le mois qui compte le plus de séances (le premier à égalité) ; nil hors d'une année.
    public var bestMonth: MonthKey? {
        var best: RecapMonthRow?
        for row in months where row.totals.sessions > (best?.totals.sessions ?? 0) { best = row }
        return best?.month
    }

    /// Les semaines du calendrier, du lundi au dimanche ; nil hors du mois. Vide pour une année.
    public var weeks: [[RecapDay?]] {
        guard period.kind != .year, let first = days.first else { return [] }
        var cells: [RecapDay?] = Array(repeating: nil, count: RecapPeriod.mondayIndex(of: first.day))
        cells.append(contentsOf: days.map { Optional($0) })
        while cells.count % 7 != 0 { cells.append(nil) }
        return stride(from: 0, to: cells.count, by: 7).map { Array(cells[$0..<($0 + 7)]) }
    }

    private static func monthRows(_ days: [RecapDay]) -> [RecapMonthRow] {
        let byMonth = Dictionary(grouping: days) { MonthKey($0.day) }
        return byMonth.keys.sorted().map { month in
            let list = byMonth[month] ?? []
            var cells: [RecapDay?] = list.map { Optional($0) }
            while cells.count < 31 { cells.append(nil) }
            return RecapMonthRow(month: month, cells: cells, totals: RecapTotals(list))
        }
    }
}

public enum RecapBuilder {
    /// Le récap d'une période. Entrées et séances peuvent en déborder : ce qui tombe en dehors est ignoré.
    public static func build(period: RecapPeriod, entries: [DayEntry], sessions: [RecapSession]) -> RecapStats {
        var days = period.days.map(RecapDay.init(day:))
        let index = Dictionary(uniqueKeysWithValues: days.enumerated().map { ($0.element.day, $0.offset) })
        for session in sessions where session.isDone {
            guard let day = session.day, let position = index[day] else { continue }
            merge(session, into: &days[position])
        }
        for entry in entries {
            guard let day = entry.day, let position = index[day] else { continue }
            merge(entry, into: &days[position])
        }
        return RecapStats(period: period, days: days)
    }

    private static func merge(_ session: RecapSession, into day: inout RecapDay) {
        day.sessionCount += 1
        if let name = RecapMath.text(session.name) { day.sessionNames.append(name) }
        RecapMath.add(session.calories, to: &day.calories)
        RecapMath.add(session.durationMin, to: &day.durationMin)
        RecapMath.add(session.volumeKg, to: &day.volumeKg)
        RecapMath.add(session.distanceKm, to: &day.distanceKm)
        RecapMath.add(session.sets, to: &day.sets)
        RecapMath.add(session.reps, to: &day.reps)
        RecapMath.add(session.records, to: &day.records)
        if let rate = RecapMath.positive(session.averageHeartRate) { day.averageHeartRates.append(rate) }
        if let rate = RecapMath.positive(session.maxHeartRate) { day.maxHeartRate = max(day.maxHeartRate ?? 0, rate) }
    }

    private static func merge(_ entry: DayEntry, into day: inout RecapDay) {
        day.hasEntry = hasContent(entry)
        day.isRest = entry.restDay == true
        day.isExcluded = entry.excludeFromStats == true
        if !day.isExcluded {
            day.steps = RecapMath.positive(entry.steps)
            day.kcalIn = RecapMath.positive(entry.kcalIn)
            day.kcalOut = RecapMath.positive(entry.kcalOut)
            day.protein = RecapMath.positive(entry.p)
            day.carbs = RecapMath.positive(entry.c)
            day.fat = RecapMath.positive(entry.f)
            day.water = RecapMath.positive((entry.water ?? 0) + (entry.otherDrink ?? 0))
            day.sleepHours = RecapMath.positive(entry.sleepHours)
            day.sleepQuality = RecapMath.positive(entry.sleepQuality)
            day.restingHeartRate = RecapMath.positive(entry.restingHr)
            day.hrv = RecapMath.positive(entry.hrv)
            day.soreness = RecapMath.positive(entry.soreness)
            day.mood = RecapMath.positive(entry.mood)
            day.weight = RecapMath.positive(entry.weight) ?? day.weight
            day.bodyFatPercent = RecapMath.positive(entry.bodyFatPercent) ?? day.bodyFatPercent
            day.waistCm = RecapMath.positive(entry.waistCm) ?? day.waistCm
        }
        // Le journal ne prend le relais que si aucune séance n'est enregistrée ce jour-là.
        if day.sessionCount == 0, hasWorkout(entry) {
            day.sessionCount = 1
            if let name = RecapMath.text(entry.session) { day.sessionNames.append(name) }
            day.calories = RecapMath.positive(entry.sessionCals)
            day.durationMin = RecapMath.positive(entry.sessionDurationMin)
        }
    }

    /// Le serveur crée parfois une ligne vide (séance prévue puis non faite) : elle n'allume pas la case.
    /// Les valeurs calculées (`kcalOut`, `balance`, `tef`) ne comptent pas comme une saisie.
    static func hasContent(_ entry: DayEntry) -> Bool {
        let food: [Double?] = [entry.kcalIn, entry.p, entry.c, entry.f, entry.water, entry.otherDrink]
        let effort: [Double?] = [entry.steps, entry.sessionSteps, entry.sessionDurationMin, entry.sessionCals]
        let recovery: [Double?] = [entry.sleepHours, entry.sleepQuality, entry.restingHr, entry.hrv, entry.soreness, entry.mood]
        let body: [Double?] = [entry.weight, entry.waistCm, entry.hipsCm, entry.chestCm, entry.armCm, entry.thighCm,
                               entry.neckCm, entry.bodyFatPercent]
        if (food + effort + recovery + body).contains(where: { ($0 ?? 0) != 0 }) { return true }
        if RecapMath.text(entry.session) != nil || RecapMath.text(entry.notes) != nil { return true }
        // « 0 » : un « non » relu en texte.
        if let poop = RecapMath.text(entry.poop), poop != "0" { return true }
        return entry.excludeFromStats == true || entry.restDay == true
    }

    static func hasWorkout(_ entry: DayEntry) -> Bool {
        RecapMath.text(entry.session) != nil
            || RecapMath.positive(entry.sessionDurationMin) != nil
            || RecapMath.positive(entry.sessionCals) != nil
            || RecapMath.positive(entry.sessionSteps) != nil
    }
}

/// Petits calculs communs, arrondis comme `Math.round` du web (la moitié monte toujours).
enum RecapMath {
    static func round(_ value: Double) -> Double { (value + 0.5).rounded(.down) }
    static func round1(_ value: Double) -> Double { round(value * 10) / 10 }

    /// La base garde souvent 0 pour « non noté » : seule une valeur positive est une mesure.
    static func positive(_ value: Double?) -> Double? {
        guard let value, value.isFinite, value > 0 else { return nil }
        return value
    }

    static func add(_ value: Double?, to total: inout Double?) {
        guard let value = positive(value) else { return }
        total = (total ?? 0) + value
    }

    static func text(_ value: String?) -> String? {
        let trimmed = (value ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}
