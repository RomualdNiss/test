import Foundation
import Observation

// Coach de la semaine et journal (tableau ou calendrier) du profil (lot Profil de la refonte).

// MARK: Coach de la semaine

/// Les bilans hebdomadaires du coach (`GET /insights?periodType=weekly`), du plus récent au plus ancien.
@MainActor
@Observable
public final class WeeklyCoachModel {
    public private(set) var state: Loadable<[Insight]> = .idle
    public static let limit = 6
    private let context: FadioContext

    public init(context: FadioContext) {
        self.context = context
    }

    public var latest: Insight? { state.value?.first }
    public var older: [Insight] { Array((state.value ?? []).dropFirst()) }

    public func load() async {
        state.startLoading()
        let result: Loadable<LooseList<Insight>> = await context.reader.load(
            Endpoints.insights(periodType: .weekly, limit: Self.limit), previous: .idle)
        switch result {
        case .loaded(let list, let stale):
            state = .loaded(CoachOrdering.newestFirst(list.items), isStale: stale)
        case .failed(let error, _):
            state = .failed(error, previous: state.value)
        default:
            break
        }
    }
}

public enum CoachOrdering {
    /// Les bilans du plus récent au plus ancien (début de période), les hebdomadaires seulement.
    public static func newestFirst(_ insights: [Insight]) -> [Insight] {
        insights.filter { $0.periodType == nil || $0.periodTypeValue == .weekly }
            .sorted { ($0.periodStart ?? "") > ($1.periodStart ?? "") }
    }
}

// MARK: Journal

public enum JournalColumn: String, CaseIterable, Sendable {
    case kcal, burned, balance, steps, weight, workout, minutes, protein, carbs, fat, sleep, water, notes

    public static let defaults: [JournalColumn] = [.kcal, .steps, .weight, .workout]

    /// Une colonne de texte libre, plus large que les chiffres.
    public var isText: Bool { self == .workout || self == .notes }
}

/// Une journée du journal, telle que le tableau la montre.
public struct JournalRow: Equatable, Identifiable, Sendable {
    public var day: DayKey
    public var kcalIn: Double?
    public var kcalOut: Double?
    /// Mangé moins dépensé (négatif : déficit).
    public var balance: Double?
    public var protein: Double?
    public var carbs: Double?
    public var fat: Double?
    public var workoutMinutes: Double?
    public var steps: Double?
    public var weight: Double?
    /// Noms des séances du jour (ou celui noté dans le journal).
    public var workouts: [String]
    public var sleepHours: Double?
    /// Eau et autres boissons, en litres.
    public var water: Double?
    public var notes: String?
    public var isRest: Bool
    public var isLogged: Bool
    public var id: String { day.rawValue }

    public var hasWorkout: Bool { !workouts.isEmpty }
}

/// Une case du calendrier (nil = case vide avant le 1er ou après le dernier jour).
public struct JournalCalendarDay: Equatable, Identifiable, Sendable {
    public var day: DayKey
    public var hasWorkout: Bool
    public var isLogged: Bool
    public var isRest: Bool
    public var isToday: Bool
    public var isFuture: Bool
    public var id: String { day.rawValue }
}

public enum JournalBuilder {
    /// Les journées (journal et séances réunis), de la plus récente à la plus ancienne.
    public static func rows(entries: [DayEntry], sessionsByDay: [DayKey: [WorkoutSession]]) -> [JournalRow] {
        var byDay: [DayKey: DayEntry] = [:]
        for entry in entries {
            if let day = entry.day { byDay[day] = entry }
        }
        let days = Set(byDay.keys).union(sessionsByDay.keys)
        return days.sorted(by: >).compactMap { day in
            let entry = byDay[day]
            var names = (sessionsByDay[day] ?? []).map { ($0.name ?? "").trimmingCharacters(in: .whitespacesAndNewlines) }
            if names.isEmpty, let entry, EntryContent.hasWorkout(entry) {
                names = [(entry.session ?? "").trimmingCharacters(in: .whitespacesAndNewlines)]
            }
            let isLogged = entry.map(EntryContent.hasContent) ?? false
            guard isLogged || !names.isEmpty else { return nil }
            let liquids = (entry?.water ?? 0) + (entry?.otherDrink ?? 0)
            let note = entry?.notes?.trimmingCharacters(in: .whitespacesAndNewlines)
            // La durée vient des séances ; celle notée à la main ne sert que sans séance enregistrée.
            let recorded = (sessionsByDay[day] ?? []).compactMap(\.durationSec).reduce(0, +) / 60
            let kcalIn = positive(entry?.kcalIn), kcalOut = positive(entry?.kcalOut)
            // Sans repas noté, « −2 200 » ne serait pas un déficit mais un oubli.
            let balance: Double? = kcalIn.flatMap { eaten in entry?.balance ?? kcalOut.map { eaten - $0 } }
            return JournalRow(day: day, kcalIn: kcalIn, kcalOut: kcalOut, balance: balance, protein: positive(entry?.p),
                              carbs: positive(entry?.c), fat: positive(entry?.f),
                              workoutMinutes: positive(recorded) ?? positive(entry?.sessionDurationMin), steps: positive(entry?.steps), weight: positive(entry?.weight),
                              workouts: names, sleepHours: positive(entry?.sleepHours), water: liquids > 0 ? liquids : nil,
                              notes: (note ?? "").isEmpty ? nil : note, isRest: entry?.restDay == true, isLogged: isLogged)
        }
    }

    /// Les cases d'un mois, semaines du lundi au dimanche (nil pour les cases hors du mois).
    public static func calendar(month: MonthKey, rows: [JournalRow], today: DayKey, context: FadioContext) -> [JournalCalendarDay?] {
        let byDay = Dictionary(rows.map { ($0.day, $0) }, uniquingKeysWith: { first, _ in first })
        let days = DayMath.days(of: month)
        guard let first = days.first else { return [] }
        let leading = DayMath.days(from: context.weekStart(containing: first), to: first)
        var cells: [JournalCalendarDay?] = Array(repeating: nil, count: max(leading, 0))
        for day in days {
            let row = byDay[day]
            cells.append(JournalCalendarDay(day: day, hasWorkout: row?.hasWorkout ?? false, isLogged: row?.isLogged ?? false,
                                            isRest: row?.isRest ?? false, isToday: day == today, isFuture: day > today))
        }
        while cells.count % 7 != 0 { cells.append(nil) }
        return cells
    }

    private static func positive(_ value: Double?) -> Double? {
        guard let value, value > 0 else { return nil }
        return value
    }
}

/// L'export CSV du journal (pour un tableur), fait sur l'iPhone. En-têtes : codes stables, pas des phrases.
public enum JournalCSV {
    public static func make(_ rows: [JournalRow], columns: [JournalColumn] = JournalColumn.allCases) -> String {
        var lines = [(["date"] + columns.map(\.rawValue)).joined(separator: ",")]
        for row in rows.sorted(by: { $0.day < $1.day }) {
            var fields = [row.day.rawValue]
            for column in columns {
                switch column {
                case .kcal: fields.append(number(row.kcalIn, places: 0))
                case .burned: fields.append(number(row.kcalOut, places: 0))
                case .balance: fields.append(number(row.balance, places: 0))
                case .minutes: fields.append(number(row.workoutMinutes, places: 0))
                case .protein: fields.append(number(row.protein, places: 0))
                case .carbs: fields.append(number(row.carbs, places: 0))
                case .fat: fields.append(number(row.fat, places: 0))
                case .steps: fields.append(number(row.steps, places: 0))
                case .weight: fields.append(number(row.weight, places: 1))
                case .workout: fields.append(escape(row.workouts.joined(separator: " + ")))
                case .sleep: fields.append(number(row.sleepHours, places: 1))
                case .water: fields.append(number(row.water, places: 2))
                case .notes: fields.append(escape(row.notes ?? ""))
                }
            }
            lines.append(fields.joined(separator: ","))
        }
        return lines.joined(separator: "\n") + "\n"
    }

    static func number(_ value: Double?, places: Int) -> String {
        guard let value else { return "" }
        let factor = pow(10, Double(places))
        let rounded = (value * factor).rounded() / factor
        if places == 0 { return String(Int(rounded)) }
        var text = String(rounded)
        if text.hasSuffix(".0") { text.removeLast(2) }
        return text
    }

    static func escape(_ text: String) -> String {
        guard text.contains(",") || text.contains("\"") || text.contains("\n") else { return text }
        return "\"" + text.replacingOccurrences(of: "\"", with: "\"\"") + "\""
    }
}

@MainActor
@Observable
public final class JournalModel {
    public enum Mode: String, CaseIterable, Sendable { case table, calendar }

    public var mode: Mode = .table
    public private(set) var columns: [JournalColumn] = JournalColumn.defaults
    public private(set) var rows: Loadable<[JournalRow]> = .idle
    /// Le plus ancien jour déjà lu.
    public private(set) var oldestLoaded: DayKey
    /// Le mois montré par le calendrier.
    public private(set) var calendarMonth: MonthKey
    public private(set) var isLoadingMore = false

    /// Jours lus à chaque page.
    public static let pageDays = 30
    private let context: FadioContext
    private let store: DeviceProfileStoring?
    private static let columnsKey = "journalColumns"
    private var entries: [DayKey: DayEntry] = [:]
    private var sessions: [String: WorkoutSession] = [:]

    /// `store` : où les colonnes choisies sont gardées (par compte, sur cet iPhone).
    public init(context: FadioContext, store: DeviceProfileStoring? = nil) {
        self.context = context
        self.store = store
        if let data = store?.data(for: Self.columnsKey), let saved = try? JSONDecoder().decode([String].self, from: data) {
            // Une colonne inconnue (autre version de l'app) est ignorée, un doublon aussi.
            var known: [JournalColumn] = []
            for column in saved.compactMap(JournalColumn.init(rawValue:)) where !known.contains(column) { known.append(column) }
            if !known.isEmpty { columns = known }
        }
        let today = context.today
        oldestLoaded = today.adding(days: 1)
        calendarMonth = MonthKey(today)
    }

    public var today: DayKey { context.today }

    public func isShown(_ column: JournalColumn) -> Bool { columns.contains(column) }

    /// Les colonnes qu'on peut ajouter.
    public var hiddenColumns: [JournalColumn] { JournalColumn.allCases.filter { !columns.contains($0) } }

    /// Montre une colonne (à la fin, où on la voit arriver) ou la cache ; il en reste toujours une.
    public func toggle(_ column: JournalColumn) {
        if columns.contains(column) {
            guard columns.count > 1 else { return }
            columns.removeAll { $0 == column }
        } else {
            columns.append(column)
        }
        saveColumns()
    }

    /// Range les colonnes (mêmes indices que `onMove`).
    public func moveColumns(from source: IndexSet, to destination: Int) {
        let moving = source.filter { columns.indices.contains($0) }.map { columns[$0] }
        guard !moving.isEmpty else { return }
        let target = destination - source.filter { $0 < destination }.count
        var next = columns
        next.removeAll { moving.contains($0) }
        next.insert(contentsOf: moving, at: min(max(target, 0), next.count))
        columns = next
        saveColumns()
    }

    public func resetColumns() {
        columns = JournalColumn.defaults
        saveColumns()
    }

    private func saveColumns() {
        store?.set(try? JSONEncoder().encode(columns.map(\.rawValue)), for: Self.columnsKey)
    }

    public var calendarDays: [JournalCalendarDay?] {
        JournalBuilder.calendar(month: calendarMonth, rows: rows.value ?? [], today: context.today, context: context)
    }

    public var canShowNextMonth: Bool { calendarMonth < MonthKey(context.today) }

    /// Première page : les 30 derniers jours (et tout le mois en cours).
    public func load() async {
        entries = [:]
        sessions = [:]
        let today = context.today
        let from = min(today.adding(days: -(Self.pageDays - 1)), DayMath.firstDay(of: MonthKey(today)))
        oldestLoaded = today.adding(days: 1)
        rows.startLoading()
        await fetch(from: from, to: today, replacing: true)
    }

    /// La page d'avant.
    public func loadMore() async {
        guard !isLoadingMore else { return }
        isLoadingMore = true
        defer { isLoadingMore = false }
        let to = oldestLoaded.adding(days: -1)
        await fetch(from: to.adding(days: -(Self.pageDays - 1)), to: to, replacing: false)
    }

    public func showPreviousMonth() async {
        calendarMonth = DayMath.previous(calendarMonth)
        let first = DayMath.firstDay(of: calendarMonth)
        if first < oldestLoaded {
            await fetch(from: first, to: oldestLoaded.adding(days: -1), replacing: false)
        }
    }

    public func showNextMonth() {
        guard canShowNextMonth else { return }
        calendarMonth = DayMath.next(calendarMonth)
    }

    /// Le CSV des journées déjà lues (colonnes choisies).
    public var csv: String { JournalCSV.make(rows.value ?? [], columns: columns) }

    private func fetch(from: DayKey, to: DayKey, replacing: Bool) async {
        guard from <= to else { return }
        let reader = context.reader
        async let e: Loadable<LenientList<DayEntry>> = reader.load(Endpoints.entries(from: from, to: to), previous: .idle)
        async let s: Loadable<WorkoutSessionPage> = reader.load(
            Endpoints.workoutSessions(WorkoutSessionQuery(view: .summary, status: .completed, from: from, to: to,
                                                          limit: WorkoutSessionQuery.maximumLimit)),
            previous: .idle)
        let (loadedEntries, loadedSessions) = await (e, s)
        guard let list = loadedEntries.value else {
            if let error = loadedEntries.error {
                rows = replacing ? .failed(error, previous: nil) : .failed(error, previous: rows.value)
            }
            return
        }
        for entry in list.items {
            if let day = entry.day { entries[day] = entry }
        }
        for session in loadedSessions.value?.sessions ?? [] { sessions[session.id] = session }
        oldestLoaded = min(oldestLoaded, from)
        let built = JournalBuilder.rows(entries: Array(entries.values),
                                        sessionsByDay: WorkoutDays.byDay(Array(sessions.values), context: context))
        rows = .loaded(built, isStale: loadedEntries.isStale)
    }
}
