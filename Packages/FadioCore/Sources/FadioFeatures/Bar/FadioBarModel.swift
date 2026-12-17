import Foundation
import Observation

/// Une action de la barre qui attend quelques secondes avant de partir : le temps d'annuler.
public struct BarPendingAction: Equatable, Identifiable, Sendable {
    public let id: UUID
    public let intent: BarIntent
    public let day: DayKey

    public init(id: UUID = UUID(), intent: BarIntent, day: DayKey) {
        self.id = id
        self.intent = intent
        self.day = day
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

    /// Ce que la barre comprend de la saisie en cours (pour un aperçu sous le champ).
    public var preview: BarIntent { BarParser.parse(text, programs: today.programDays) }

    /// Valide la saisie.
    public func submit() async {
        let intent = BarParser.parse(text, programs: today.programDays)
        await handle(intent)
    }

    public func handle(_ intent: BarIntent) async {
        error = nil
        switch intent {
        case .empty:
            return
        case .choose(_, let options):
            choices = options
        case .water, .weight, .steps:
            choices = []
            text = ""
            schedule(intent)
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
            router.present(.nutrition(.logMeal(day: today.context.today, slotKey: nil, query: query)))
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

    /// Annule l'action en attente : rien ne part.
    public func undo() {
        commitTask?.cancel()
        commitTask = nil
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

    private func schedule(_ intent: BarIntent) {
        // Une nouvelle action envoie d'abord la précédente.
        if let previous = pending {
            commitTask?.cancel()
            Task { await self.send(previous) }
        }
        let action = BarPendingAction(intent: intent, day: today.context.today)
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

    private func commitIfPending(_ id: UUID) async {
        guard let action = pending, action.id == id else { return }
        pending = nil
        commitTask = nil
        await send(action)
    }

    private func send(_ action: BarPendingAction) async {
        let ok: Bool
        switch action.intent {
        case .water(let liters): ok = await today.logWater(liters: liters, on: action.day)
        case .weight(let kg): ok = await today.logWeight(kg: kg, on: action.day)
        case .steps(let steps): ok = await today.logSteps(steps, on: action.day)
        default: ok = false
        }
        if ok {
            lastSent = action.intent
        } else {
            error = today.writeError ?? APIError(kind: .validation)
        }
    }
}
