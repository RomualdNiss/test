import Foundation
import Observation

/// L'état de l'onglet Aujourd'hui (et des faits du jour pour la barre Fadio).
/// Lectures avec cache hors ligne ; écritures par la file, montrées tout de suite (optimiste).
@MainActor
@Observable
public final class TodayModel {
    public private(set) var day: DayKey
    /// Compte les demandes « montre ce jour » : l'écran revient alors à la vue Jour, même pour le jour déjà affiché.
    public private(set) var dayRequests = 0
    public private(set) var summary: Loadable<DaySummary> = .idle
    public private(set) var meals: Loadable<[Meal]> = .idle
    public private(set) var sessions: Loadable<[WorkoutSession]> = .idle
    public private(set) var settings: UserSettings?
    public private(set) var routines: [Routine] = []
    public private(set) var openIssues: [DataQualityIssue] = []
    /// Les incohérences que l'utilisateur peut corriger (le reste ne s'affiche pas).
    public var userIssues: [DataQualityIssue] { openIssues.filter(\.isUserFacing) }

    /// L'incohérence ouverte qui vise une mesure (`weight`…), pour une pastille discrète sur son widget.
    public func userIssue(for field: String) -> DataQualityIssue? {
        userIssues.first { $0.field == field }
    }
    public private(set) var latestWeeklyInsight: Insight?
    private var water = WaterLedger()
    /// Eau notée sur cet iPhone et pas encore relue depuis le serveur (par jour), gestes annulables compris.
    public var pendingWater: [DayKey: Double] { water.pendingByDay }
    /// Pesée notée sur cet iPhone et pas encore relue (par jour).
    public private(set) var pendingWeight: [DayKey: Double] = [:]
    /// Récupération notée sur cet iPhone et pas encore relue.
    public private(set) var loggedRecoveryDays: Set<DayKey> = []
    /// Dernière écriture impossible à mettre dans la file.
    public private(set) var writeError: APIError?

    @ObservationIgnored public let context: FadioContext
    @ObservationIgnored public let memory: TodayMemory
    /// Vrai quand on regarde « aujourd'hui » : après minuit, on passe tout seul au nouveau jour.
    @ObservationIgnored private var followsToday = true
    /// Les lectures se croisent parfois : une réponse plus ancienne que celle affichée est ignorée.
    @ObservationIgnored private var lastLoad = 0
    @ObservationIgnored private var lastShownLoad = 0

    public init(context: FadioContext, memory: TodayMemory) {
        self.context = context
        self.memory = memory
        self.day = context.today
    }

    public var isToday: Bool { day == context.today }
    public var canGoForward: Bool { day < context.today }

    // MARK: Navigation dans les jours

    public func show(_ day: DayKey) async {
        guard day <= context.today else { return }
        followsToday = day == context.today
        self.day = day
        dayRequests += 1
        summary = .idle
        meals = .idle
        sessions = .idle
        await load()
    }

    public func previousDay() async { await show(day.adding(days: -1)) }
    public func nextDay() async { await show(day.adding(days: 1)) }
    public func goToToday() async { await show(context.today) }

    // MARK: Lecture

    /// Charge la journée affichée ; garde ce qu'on montrait si le réseau manque.
    public func load() async {
        if followsToday, day != context.today {
            day = context.today
            summary = .idle
            meals = .idle
            sessions = .idle
        }
        let day = self.day
        let reader = context.reader
        lastLoad += 1
        let load = lastLoad
        let queue = await context.writer.pendingIDs()
        let sentWater = water.sent(queue: queue)
        guard day == self.day else { return }
        summary.startLoading()
        meals.startLoading()
        sessions.startLoading()

        async let summaryResult = reader.load(Endpoints.day(day), previous: summary, as: DaySummary.self)
        async let mealsResult = reader.load(Endpoints.meals(on: day), previous: meals.map { LenientList(items: $0) }, as: LenientList<Meal>.self)
        async let sessionsResult = reader.load(Endpoints.workoutSessions(WorkoutSessionQuery(date: day)),
                                               previous: sessions.map { WorkoutSessionPage(sessions: $0) }, as: WorkoutSessionPage.self)
        async let settingsResult: Fresh<UserSettings>? = try? reader.fetch(Endpoints.settings())
        async let routinesResult: Fresh<RoutineList>? = try? reader.fetch(Endpoints.routines())
        async let issuesResult: Fresh<LooseList<DataQualityIssue>>? = try? reader.fetch(
            Endpoints.dataQualityIssues(status: .open, days: 14, refresh: false, limit: 20))
        async let insightResult: Fresh<LooseList<Insight>>? = try? reader.fetch(
            Endpoints.insights(periodType: .weekly, limit: 1))

        let (s, m, w) = await (summaryResult, mealsResult, sessionsResult)
        guard day == self.day, load > lastShownLoad else { return }
        lastShownLoad = load
        // Avant d'afficher la journée relue : le total d'eau ne doit pas compter deux fois, ni reculer.
        if !s.isStale, s.error == nil {
            water.received(total: s.value?.entry?.water ?? 0, day: day, sent: sentWater)
            pendingWeight[day] = nil
        }
        summary = s
        meals = m.map(\.items)
        sessions = w.map(\.sessions)
        if let fresh = await settingsResult { settings = fresh.value }
        if let fresh = await routinesResult { routines = fresh.value.routines.filter { !$0.isArchived } }
        if let fresh = await issuesResult { openIssues = fresh.value.items.filter { ($0.statusValue ?? .open) == .open } }
        if let fresh = await insightResult { latestWeeklyInsight = fresh.value.items.first }
    }

    // MARK: Faits dérivés (lus, jamais recalculés)

    public var entry: DayEntry? { summary.value?.entry }
    public var mealSlotKeys: [String] { (settings ?? UserSettings()).resolvedMealSlots.map(\.key) }
    public var mealSlots: [MealSlot] { (settings ?? UserSettings()).resolvedMealSlots }

    public func label(forSlot key: String) -> String? {
        mealSlots.first { $0.key == key }?.label
    }

    /// L'eau du jour affiché, écritures en attente comprises.
    public var waterLiters: Double { max(0, (entry?.water ?? 0) + (pendingWater[day] ?? 0)) }
    public var weightKg: Double? { pendingWeight[day] ?? entry?.weight }
    public var hydrationGoal: Double? { summary.value?.goals?.hydration ?? settings?.hydrationGoal }

    public var ring: DayEnergy? { summary.value.map(DayEnergy.init(summary:)) }

    public var inProgressSession: SessionRef? {
        (sessions.value ?? []).first { $0.statusValue == .inProgress }.map { SessionRef(id: $0.id, name: $0.name) }
    }

    public var plannedSession: SessionRef? {
        (sessions.value ?? []).first { $0.statusValue == .planned }.map { SessionRef(id: $0.id, name: $0.name) }
    }

    public var feed: [DayFeedItem] {
        DayFeedBuilder.build(entry: entry, goals: summary.value?.goals, meals: meals.value ?? [], sessions: sessions.value ?? [],
                             mealSlotKeys: mealSlotKeys, extraWaterLiters: pendingWater[day] ?? 0,
                             weightOverride: pendingWeight[day])
    }

    /// La carte Maintenant (aujourd'hui seulement).
    public var now: NowItem? {
        guard isToday, summary.value != nil || summary.isStale else { return nil }
        let calendar = context.calendar
        let weekday = calendar.component(.weekday, from: context.now())
        let iso = weekday == 1 ? 7 : weekday - 1
        let waterLeft = summary.value?.waterRemaining(extra: pendingWater[day] ?? 0)
        return NowRules.pick(NowInput(
            hour: context.hour,
            isoWeekday: iso,
            inProgress: inProgressSession,
            planned: plannedSession,
            pendingDraftIDs: memory.pendingDraftIDs,
            hasWeightToday: weightKg != nil,
            mealSlotKeys: mealSlotKeys,
            loggedSlotKeys: Set((meals.value ?? []).compactMap(\.mealSlotKey)),
            waterLiters: waterLiters,
            waterGoalLiters: hydrationGoal,
            waterRemainingLiters: waterLeft,
            hydrationOnTarget: waterLeft == 0,
            openIssues: openIssues,
            latestWeeklyInsight: latestWeeklyInsight,
            seenInsightIDs: memory.seenInsightIDs,
            hasRecovery: loggedRecoveryDays.contains(day) || memory.hasLoggedRecovery(on: day)
                || RecoveryValues.isLogged(in: entry)
        ))
    }

    /// Les jours de programme connus, pour que la barre reconnaisse « push ».
    public var programDays: [BarProgramDay] {
        routines.flatMap { routine in
            routine.sortedDays.compactMap { day -> BarProgramDay? in
                guard let name = day.name ?? routine.name else { return nil }
                return BarProgramDay(routineId: routine.id, dayId: day.id, name: name, routineName: routine.name)
            }
        }
    }

    public var suggestionInput: BarSuggestionInput {
        guard isToday else { return BarSuggestionInput(hour: context.hour, mealSlotKeys: mealSlotKeys, hasWeightToday: true) }
        return BarSuggestionInput(hour: context.hour, mealSlotKeys: mealSlotKeys,
                                  loggedSlotKeys: Set((meals.value ?? []).compactMap(\.mealSlotKey)),
                                  hasWeightToday: weightKg != nil, waterLiters: waterLiters, waterGoalLiters: hydrationGoal,
                                  plannedSession: plannedSession, inProgressSession: inProgressSession)
    }

    // MARK: Écritures (file + optimiste)

    /// Ajoute de l'eau. Le total monte tout de suite, avant même l'écriture dans la file.
    /// `held` : le geste annulable (`holdWater`) que cet ajout confirme.
    @discardableResult
    public func logWater(liters: Double, on day: DayKey? = nil, held: UUID? = nil) async -> Bool {
        let target = day ?? context.today
        guard liters > 0 else { return false }
        return await writeWater(liters, on: target, id: held ?? UUID()) {
            try Endpoints.logWater(liters: liters, on: target)
        }
    }

    /// Retire de l'eau du jour affiché (jamais sous zéro). Le serveur n'a pas de « moins » :
    /// on lui envoie le nouveau total, après les ajouts déjà dans la file.
    @discardableResult
    public func removeWater(liters: Double) async -> Bool {
        let removed = min(liters, waterLiters)
        guard removed > 0, summary.value != nil else { return false }
        let day = self.day
        let total = ((waterLiters - removed) * 1000).rounded() / 1000
        return await writeWater(-removed, on: day, id: UUID()) {
            try Endpoints.updateEntry(.date(day), EntryFields(water: total, force: true))
        }
    }

    /// Compte tout de suite une quantité encore annulable, sans rien envoyer.
    func holdWater(_ id: UUID, liters: Double, on day: DayKey) {
        water.put(id, liters: liters, day: day)
    }

    func releaseWater(_ id: UUID) {
        water.remove(id)
    }

    private func writeWater(_ change: Double, on day: DayKey, id: UUID, _ request: () throws -> APIRequest) async -> Bool {
        water.put(id, liters: change, day: day)
        do {
            let write = try await context.writer.enqueue(request(), label: "water")
            water.queued(id, as: write.id)
            writeError = nil
            return true
        } catch {
            water.remove(id)
            writeError = error as? APIError ?? APIError(kind: .transport)
            return false
        }
    }

    @discardableResult
    public func logWeight(kg: Double, on day: DayKey? = nil) async -> Bool {
        let target = day ?? context.today
        guard BarParser.weightRange.contains(kg) else { return false }
        do {
            try await context.writer.enqueue(Endpoints.quickLog(.weight(kg, on: target)), label: "weight")
            pendingWeight[target] = kg
            writeError = nil
            return true
        } catch {
            writeError = error as? APIError ?? APIError(kind: .transport)
            return false
        }
    }

    @discardableResult
    public func logSteps(_ steps: Int, on day: DayKey? = nil) async -> Bool {
        let target = day ?? context.today
        guard steps > 0 else { return false }
        do {
            try await context.writer.enqueue(Endpoints.quickLog(.steps(Double(steps), on: target)), label: "steps")
            writeError = nil
            return true
        } catch {
            writeError = error as? APIError ?? APIError(kind: .transport)
            return false
        }
    }

    /// Le sommeil seul, dit dans la barre. Le ressenti (courbatures, humeur) reste à noter : le bilan le demande encore.
    @discardableResult
    public func logSleep(hours: Double, on day: DayKey? = nil) async -> Bool {
        let target = day ?? context.today
        guard BarParser.sleepRange.contains(hours) else { return false }
        do {
            let log = QuickLog.recovery(sleepHours: hours, sleepQuality: nil, restingHr: nil, hrv: nil, soreness: nil,
                                        mood: nil, restDay: nil, on: target)
            try await context.writer.enqueue(Endpoints.quickLog(log), label: "recovery")
            writeError = nil
            return true
        } catch {
            writeError = error as? APIError ?? APIError(kind: .transport)
            return false
        }
    }

    @discardableResult
    public func logRecovery(_ values: RecoveryValues, on day: DayKey? = nil) async -> Bool {
        let target = day ?? self.day
        guard !values.isEmpty else { return false }
        do {
            let log = QuickLog.recovery(sleepHours: values.sleepHours, sleepQuality: values.sleepQuality,
                                        restingHr: values.restingHr, hrv: values.hrv, soreness: values.soreness,
                                        mood: values.mood, restDay: values.restDay, on: target)
            try await context.writer.enqueue(Endpoints.quickLog(log), label: "recovery")
            memory.markRecoveryLogged(on: target)
            loggedRecoveryDays.insert(target)
            writeError = nil
            return true
        } catch {
            writeError = error as? APIError ?? APIError(kind: .transport)
            return false
        }
    }
}

/// Le check-in récupération : les champs que `quick-entry/log` (type `recovery`) accepte.
public struct RecoveryValues: Equatable, Sendable {
    public var sleepHours: Double?
    /// Échelle 1…5 (hypothèse : la doc ne donne pas l'échelle).
    public var sleepQuality: Double?
    public var restingHr: Double?
    public var hrv: Double?
    /// Échelle 1…5 (hypothèse).
    public var soreness: Double?
    /// Échelle 1…5 (hypothèse).
    public var mood: Double?
    public var restDay: Bool?

    public static let scale: ClosedRange<Double> = 1...5

    public init(sleepHours: Double? = nil, sleepQuality: Double? = nil, restingHr: Double? = nil, hrv: Double? = nil,
                soreness: Double? = nil, mood: Double? = nil, restDay: Bool? = nil) {
        self.sleepHours = sleepHours
        self.sleepQuality = sleepQuality
        self.restingHr = restingHr
        self.hrv = hrv
        self.soreness = soreness
        self.mood = mood
        self.restDay = restDay
    }

    /// Reprend ce que la journée contient déjà.
    public init(entry: DayEntry?) {
        self.init(sleepHours: entry?.sleepHours, sleepQuality: entry?.sleepQuality, restingHr: entry?.restingHr,
                  hrv: entry?.hrv, soreness: entry?.soreness, mood: entry?.mood, restDay: entry?.restDay)
    }

    /// Un ressenti a été noté ce jour-là (qualité de sommeil, courbatures, humeur) ou un jour de repos déclaré.
    public static func isLogged(in entry: DayEntry?) -> Bool {
        guard let entry else { return false }
        return [entry.sleepQuality, entry.soreness, entry.mood].contains { ($0 ?? 0) > 0 } || entry.restDay == true
    }

    public var isEmpty: Bool {
        sleepHours == nil && sleepQuality == nil && restingHr == nil && hrv == nil && soreness == nil && mood == nil && restDay == nil
    }

    /// Valeurs plausibles seulement (sommeil 0–24 h, FC 25–220, HRV 1–300, échelles 1–5).
    public var isValid: Bool {
        if let s = sleepHours, !(0...24).contains(s) { return false }
        if let hr = restingHr, !(25...220).contains(hr) { return false }
        if let h = hrv, !(1...300).contains(h) { return false }
        for v in [sleepQuality, soreness, mood] { if let v, !Self.scale.contains(v) { return false } }
        return true
    }
}
