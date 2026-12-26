import Foundation
import Observation

/// Une action de la barre qui attend quelques secondes avant de partir : le temps d'annuler.
public struct BarPendingAction: Equatable, Identifiable, Sendable {
    public let id: UUID
    /// Tout ce qui part ensemble, et s'annule ensemble (au moins une ligne).
    public let lines: [BarLine]
    /// Le geste d'eau retenu par chaque ligne ; la première porte l'identifiant de l'action.
    let holds: [UUID]

    public var intent: BarIntent { lines[0].intent }
    public var day: DayKey { lines[0].day }

    public init(id: UUID = UUID(), intent: BarIntent, day: DayKey) {
        self.init(id: id, first: BarLine(id: 0, intent: intent, day: day), others: [])
    }

    init(id: UUID = UUID(), first: BarLine, others: [BarLine]) {
        self.id = id
        lines = [first] + others
        holds = [id] + others.map { _ in UUID() }
    }
}

/// Le modèle de la barre Fadio : comprend la saisie (localement), agit, et laisse annuler.
@MainActor
@Observable
public final class FadioBarModel {
    public var text = ""
    /// Un nombre seul : l'utilisateur choisit la lecture.
    public private(set) var choices: [BarIntent] = []
    /// L'action en attente d'envoi (annulable).
    public private(set) var pending: BarPendingAction?
    /// La dernière action envoyée, pour un bref accusé.
    public private(set) var lastSent: BarIntent?
    public private(set) var error: APIError?
    /// Les repas des deux dernières semaines, pour reconnaître ceux de tous les jours.
    public private(set) var recentMeals: [Meal] = []
    /// Les lignes retirées ou corrigées, pour la phrase en cours seulement.
    private var edits = Edits()
    /// Les repas habituels déjà notés d'ici (« jour|moment »), le temps que la journée soit relue.
    private var loggedUsuals: Set<String> = []

    private struct Edits: Equatable {
        var text = ""
        var removed: Set<Int> = []
        var changed: [Int: BarLine] = [:]
    }

    /// Recopie un repas habituel à un moment d'un jour. Fourni par l'app (l'écriture appartient à la nutrition).
    @ObservationIgnored public var logUsualMeal: (@MainActor (MealIdea, String, DayKey) async -> Bool)?
    /// Commence (`true`) ou finit le jeûne. Fourni par l'app (widget et écran verrouillé suivent).
    @ObservationIgnored public var setFasting: (@MainActor (Bool) async -> Bool)?

    /// Délai d'annulation avant l'envoi (secondes).
    @ObservationIgnored public var undoWindow: Double = 4
    @ObservationIgnored private let today: TodayModel
    @ObservationIgnored private let router: AppRouter
    @ObservationIgnored private var commitTask: Task<Void, Never>?

    public init(today: TodayModel, router: AppRouter) {
        self.today = today
        self.router = router
    }

    public var suggestions: [BarSuggestion] { BarSuggestions.make(today.suggestionInput) }

    // MARK: Lecture de la phrase

    /// Ce que Fadio comprend de la saisie en cours, corrections comprises.
    public var reading: BarReading {
        let read = BarPhrase.read(text, programs: today.programDays, today: today.context.today)
        guard case .plan(var plan) = read, edits.text == text else { return read }
        plan.lines = plan.lines.filter { !edits.removed.contains($0.id) }.map { edits.changed[$0.id] ?? $0 }
        return .plan(plan)
    }

    /// Retire une ligne de ce qui va être noté. La dernière partie, la phrase s'efface.
    public func remove(_ line: BarLine) {
        startEditing()
        edits.removed.insert(line.id)
        if case .plan(let plan) = reading, plan.lines.isEmpty, plan.food == nil { text = "" }
    }

    /// Corrige une ligne (valeur ou jour) avant l'envoi.
    public func correct(_ line: BarLine) {
        guard line.day <= today.context.today else { return }
        startEditing()
        edits.changed[line.id] = line
    }

    private func startEditing() {
        if edits.text != text { edits = Edits(text: text) }
    }

    /// Vrai si « Envoyer » fait quelque chose. Une question a déjà sa réponse à l'écran, un nombre seul ses choix.
    public var canSubmit: Bool {
        switch reading {
        case .empty, .question, .single(.choose, _): return false
        case .plan, .single: return true
        }
    }

    /// Valide la saisie. Une question garde son texte : la réponse est sous le champ.
    public func submit() async {
        switch reading {
        case .empty, .question: return
        case .plan(let plan): note(plan)
        case .single(let intent, let day): await handle(intent, on: day)
        }
    }

    /// Note tout ce qui est montré, puis ouvre la recherche pour l'aliment qui reste.
    private func note(_ plan: BarPlan) {
        error = nil
        choices = []
        text = ""
        if !plan.lines.isEmpty { schedule(plan.lines) }
        if let food = plan.food {
            router.present(.nutrition(.logMeal(day: plan.foodDay, slotKey: nil, query: food)))
        }
    }

    // MARK: Habitudes

    /// Relit les repas récents (cache hors ligne compris).
    public func loadHabits() async {
        let day = today.context.today
        let request = Endpoints.meals(from: day.adding(days: -NutritionHomeModel.historyDays), to: day.adding(days: -1), limit: 200)
        guard let fresh: Fresh<LenientList<Meal>> = try? await today.context.reader.fetch(request) else { return }
        recentMeals = fresh.value.items
    }

    /// Au moins trois fois le même repas en deux semaines : en dessous, ce n'est pas une habitude.
    static let usualMinimum = 3

    /// Le repas de tous les jours à cette heure-ci, tant qu'aucun repas n'y est noté.
    public var usualMeal: (slotKey: String, meal: MealIdea)? {
        let input = today.suggestionInput
        let day = today.context.today
        guard today.isToday, let slot = MealTiming.slot(forHour: input.hour, among: input.mealSlotKeys),
              !input.loggedSlotKeys.contains(slot), !loggedUsuals.contains(CatchUp.key(day: day, slotKey: slot)),
              let usual = UsualMeal.find(slotKey: slot, before: day, meals: recentMeals, minimum: Self.usualMinimum) else { return nil }
        return (slot, usual.meal)
    }

    /// Note le repas habituel, avec le même délai d'annulation que le reste.
    public func addUsualMeal() {
        guard let usual = usualMeal else { return }
        error = nil
        schedule(.usualMeal(slotKey: usual.slotKey, name: usual.meal.itemNames.joined(separator: ", "),
                            kcal: usual.meal.kcal > 0 ? usual.meal.kcal : nil))
    }

    // MARK: Gestes

    public func handle(_ intent: BarIntent, on day: DayKey? = nil) async {
        error = nil
        switch intent {
        case .empty:
            return
        case .choose(_, let options):
            choices = options
        case .water, .weight, .steps, .sleep, .startFast, .endFast, .usualMeal:
            choices = []
            text = ""
            schedule(intent, on: day)
        case .startWorkout:
            choices = []
            text = ""
            if let live = today.inProgressSession {
                router.startWorkout(.resume(sessionId: live.id))
            } else if let planned = today.plannedSession {
                router.startWorkout(.planned(sessionId: planned.id))
            } else {
                router.startWorkout(.empty(name: nil))
            }
        case .startProgramDay(let day):
            choices = []
            text = ""
            router.startWorkout(.routineDay(routineId: day.routineId, dayId: day.dayId, name: day.name))
        case .food(let query):
            choices = []
            text = ""
            router.present(.nutrition(.logMeal(day: day ?? today.context.today, slotKey: nil, query: query)))
        }
    }

    /// Une puce de suggestion.
    public func perform(_ suggestion: BarSuggestion) async {
        let day = today.context.today
        switch suggestion {
        case .logMeal(let slot):
            router.present(.nutrition(.logMeal(day: day, slotKey: slot, query: nil)))
        case .water(let liters):
            schedule(.water(liters: liters))
        case .weighIn:
            router.present(.today(.weight(day: day)))
        case .startPlanned(let id, _):
            router.startWorkout(.planned(sessionId: id))
        case .resume(let id, _):
            router.startWorkout(.resume(sessionId: id))
        case .camera:
            openCamera()
        }
    }

    public func openCamera() {
        router.present(.nutrition(.camera(day: today.context.today, slotKey: nil, mode: .auto)))
    }

    public func dismissChoices() {
        choices = []
    }

    /// Annule l'action en attente (tous les taps cumulés) : rien ne part.
    public func undo() {
        commitTask?.cancel()
        commitTask = nil
        if let pending { release(pending) }
        pending = nil
    }

    /// Envoie tout de suite l'action en attente (fermeture de la barre, passage en arrière-plan).
    public func commitNow() async {
        commitTask?.cancel()
        commitTask = nil
        guard let action = pending else { return }
        pending = nil
        await send(action)
    }

    /// Ajoute un verre annulable au jour courant ; plusieurs taps de suite se cumulent (+0,25 → +0,5 → +0,75 l).
    public func addWater(liters: Double) {
        error = nil
        schedule(.water(liters: liters))
    }

    /// Au-delà, on envoie et on repart de zéro : le serveur refuse plus de 20 l d'un coup.
    private static let maxWaterStack = 10.0

    private func schedule(_ intent: BarIntent, on day: DayKey? = nil) {
        schedule([BarLine(id: 0, intent: intent, day: day ?? today.context.today)])
    }

    private func schedule(_ lines: [BarLine]) {
        guard var first = lines.first else { return }
        commitTask?.cancel()
        if let previous = pending {
            if lines.count == 1, previous.lines.count == 1, case .water(let before) = previous.intent, case .water(let liters) = first.intent,
               previous.day == first.day, before + liters <= Self.maxWaterStack {
                first.intent = .water(liters: ((before + liters) * 1000).rounded() / 1000)
                release(previous)
            } else {
                // Une nouvelle action envoie d'abord la précédente.
                Task { await self.send(previous) }
            }
        }
        let action = BarPendingAction(first: first, others: Array(lines.dropFirst()))
        for (line, hold) in zip(action.lines, action.holds) {
            switch line.intent {
            case .water(let liters): today.holdWater(hold, liters: liters, on: line.day)
            case .usualMeal(let slot, _, _): loggedUsuals.insert(CatchUp.key(day: line.day, slotKey: slot))
            default: break
            }
        }
        pending = action
        let delay = undoWindow
        commitTask = Task { [weak self] in
            if delay > 0 {
                try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
            }
            guard !Task.isCancelled else { return }
            await self?.commitIfPending(action.id)
        }
    }

    /// Oublie ce qu'une action retenait à l'écran.
    private func release(_ action: BarPendingAction) {
        for (line, hold) in zip(action.lines, action.holds) {
            switch line.intent {
            case .water: today.releaseWater(hold)
            case .usualMeal(let slot, _, _): loggedUsuals.remove(CatchUp.key(day: line.day, slotKey: slot))
            default: break
            }
        }
    }

    private func commitIfPending(_ id: UUID) async {
        guard let action = pending, action.id == id else { return }
        pending = nil
        commitTask = nil
        await send(action)
    }

    private func send(_ action: BarPendingAction) async {
        var failure: APIError?
        // Une ligne refusée n'arrête pas les autres.
        for (line, hold) in zip(action.lines, action.holds) {
            if await send(line, hold: hold) {
                lastSent = line.intent
            } else {
                failure = today.writeError ?? APIError(kind: .validation)
            }
        }
        if let failure { error = failure }
    }

    private func send(_ line: BarLine, hold: UUID) async -> Bool {
        switch line.intent {
        case .water(let liters): return await today.logWater(liters: liters, on: line.day, held: hold)
        case .weight(let kg): return await today.logWeight(kg: kg, on: line.day)
        case .steps(let steps): return await today.logSteps(steps, on: line.day)
        case .sleep(let hours): return await today.logSleep(hours: hours, on: line.day)
        case .startFast: return await setFasting?(true) ?? false
        case .endFast: return await setFasting?(false) ?? false
        case .usualMeal(let slot, _, _):
            let known = UsualMeal.find(slotKey: slot, before: line.day, meals: recentMeals, minimum: Self.usualMinimum)
            if let known, let logUsualMeal, await logUsualMeal(known.meal, slot, line.day) { return true }
            loggedUsuals.remove(CatchUp.key(day: line.day, slotKey: slot))
            return false
        case .startWorkout, .startProgramDay, .choose, .food, .empty: return false
        }
    }
}
