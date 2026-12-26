import Foundation
import Observation

/// L'inscription, une question par écran. Les réponses sont dans `answers` ; les chiffres viennent du serveur.
@MainActor
@Observable
public final class OnboardingModel {
    public typealias Step = OnboardingAnswers.Step

    public enum UsernameState: Equatable, Sendable {
        /// Vide ou pas encore au bon format.
        case incomplete
        case checking
        case available
        case taken
        /// Le serveur n'a pas pu répondre : l'enregistrement tranchera.
        case unknown
    }

    public enum PlanState: Equatable, Sendable {
        case idle
        case loading
        case loaded(GoalPlanPreview)
        case failed(APIError)
    }

    public var answers = OnboardingAnswers()
    public private(set) var step: Step = .name
    /// Le sens du dernier déplacement, pour l'animation.
    public private(set) var isGoingBack = false
    public private(set) var usernameState: UsernameState = .incomplete
    public private(set) var plan: PlanState = .idle
    public let paces = PaceOffersModel()
    public private(set) var isWorking = false
    public private(set) var error: APIError?
    /// Ce qui sera relié à Santé une fois l'inscription finie (`nil` : la question n'a pas été posée).
    public var healthChoice: HealthChoice?

    public struct HealthChoice: Equatable, Sendable {
        public var measures: Bool
        public var workouts: Bool
        public init(measures: Bool, workouts: Bool) {
            self.measures = measures
            self.workouts = workouts
        }
    }

    public let today: DayKey
    private let healthAvailable: Bool
    /// Le pseudo a été écrit à la main : il ne suit plus le prénom.
    private var usernameEdited = false
    private let randomNumber: () -> Int

    public init(today: DayKey, healthAvailable: Bool, randomNumber: @escaping () -> Int = { Int.random(in: 10...999) }) {
        self.today = today
        self.healthAvailable = healthAvailable
        self.randomNumber = randomNumber
    }

    public func prefill(from profile: UserProfile?, appleFirstName: String?) {
        answers.prefill(from: profile, appleFirstName: appleFirstName)
        if answers.username.isEmpty {
            answers.username = UsernameRules.suggestion(firstName: answers.firstName)
        } else {
            usernameEdited = true
        }
        usernameState = UsernameRules.isValid(answers.username) ? .checking : .incomplete
    }

    // MARK: Avancer

    public var path: [Step] { answers.path(healthAvailable: healthAvailable) }

    /// De 0 à 1, pour la barre du haut.
    public var progress: Double {
        guard let index = path.firstIndex(of: step) else { return 0 }
        return Double(index + 1) / Double(path.count)
    }

    public var isFirstStep: Bool { step == path.first }

    public var canContinue: Bool {
        guard !isWorking else { return false }
        switch step {
        case .name: return answers.isAnswered(.name, today: today) && usernameState != .taken
        case .target: return answers.isAnswered(.target, today: today) && paces.offers.contains { $0.weeklyKg == answers.weeklyKg }
        case .plan:
            guard case .loaded(let preview) = plan else { return false }
            return preview.canSave
        default: return answers.isAnswered(step, today: today)
        }
    }

    public func advance() {
        guard let index = path.firstIndex(of: step), index + 1 < path.count else { return }
        error = nil
        isGoingBack = false
        step = path[index + 1]
    }

    public func back() {
        guard !isWorking, let index = path.firstIndex(of: step), index > 0 else { return }
        error = nil
        isGoingBack = true
        step = path[index - 1]
    }

    // MARK: Prénom et pseudo

    public func setFirstName(_ text: String) {
        answers.firstName = text
        guard !usernameEdited else { return }
        setUsernameValue(UsernameRules.suggestion(firstName: text))
    }

    public func setUsername(_ text: String) {
        let name = UsernameRules.normalized(text)
        usernameEdited = !name.isEmpty
        setUsernameValue(name)
    }

    private func setUsernameValue(_ name: String) {
        guard name != answers.username else { return }
        answers.username = name
        usernameState = UsernameRules.isValid(name) ? .checking : .incomplete
    }

    /// Demande si le pseudo est libre. Un pseudo proposé par l'app et déjà pris est remplacé par un autre.
    public func checkUsername(using reader: CachingReader) async {
        for _ in 0..<4 {
            let name = answers.username
            guard UsernameRules.isValid(name) else {
                usernameState = .incomplete
                return
            }
            usernameState = .checking
            let answer = try? await reader.fetchLive(Endpoints.usernameAvailability(name), as: UsernameAvailability.self)
            // Une réponse pour un pseudo déjà changé ne compte pas.
            guard !Task.isCancelled, name == answers.username else { return }
            guard let answer else {
                usernameState = .unknown
                return
            }
            if answer.available {
                usernameState = .available
                return
            }
            usernameState = .taken
            guard !usernameEdited else { return }
            answers.username = UsernameRules.suggestion(firstName: answers.firstName, number: randomNumber())
        }
    }

    /// Enregistre le nom, puis passe à la suite. Un pseudo pris entre-temps se dit sous son champ.
    public func saveName(using reader: CachingReader, timeZone: TimeZone, language: String?) async {
        guard canContinue else { return }
        isWorking = true
        error = nil
        defer { isWorking = false }
        do {
            _ = try await reader.sendLive(Endpoints.updateMe(answers.namePatch(timeZone: timeZone, language: language)))
            usernameState = .available
            advance()
        } catch {
            let apiError = error.settingsAPIError
            if apiError.kind == .conflict {
                usernameState = .taken
                usernameEdited = true
            } else {
                self.error = apiError
            }
        }
    }

    // MARK: Garde-fous

    /// « Rester en forme », proposé quand perdre du poids n'est pas possible.
    public func switchToMaintain() {
        answers.goalType = .maintain
        paces.clear()
        // L'écran du poids visé n'existe plus dans ce parcours.
        if !path.contains(step) { step = .plan }
    }

    public func canLose() -> Bool {
        answers.goalType != .lose || PlanRules.hasRoomToLose(currentKg: answers.weightKg, heightCm: answers.heightCm)
    }

    // MARK: Rythme et plan

    public func loadPaces(using reader: CachingReader) async {
        await paces.load(paces: PlanRules.paces, draft: { answers.draft(weekly: $0) }) { draft in
            try await reader.fetchLive(Endpoints.goalPlanPreview(draft))
        }
        // Un rythme choisi avant de changer de poids visé peut ne plus être possible.
        if paces.state == .loaded, let chosen = answers.weeklyKg, !paces.offers.contains(where: { $0.weeklyKg == chosen }) {
            answers.weeklyKg = nil
        }
    }

    public func loadPlan(using reader: CachingReader) async {
        guard let draft = answers.draft() else {
            plan = .idle
            return
        }
        plan = .loading
        do {
            let preview: GoalPlanPreview = try await reader.fetchLive(Endpoints.goalPlanPreview(draft))
            guard !Task.isCancelled, draft == answers.draft() else { return }
            plan = .loaded(preview)
        } catch {
            guard !Task.isCancelled, draft == answers.draft() else { return }
            plan = .failed(error.settingsAPIError)
        }
    }

    /// Enregistre le plan, finit l'inscription, puis note la première pesée. Tout se rejoue sans dégât.
    /// La pesée vient en dernier : dès qu'elle existe, le poids du profil ne s'écrit plus à la main.
    public func finish(using reader: CachingReader, logWeight: (APIRequest) async throws -> Void) async -> Bool {
        guard canContinue, let draft = answers.draft() else { return false }
        isWorking = true
        error = nil
        defer { isWorking = false }
        do {
            let _: GoalPlanSaveResult = try await reader.fetchLive(Endpoints.saveGoalPlan(draft))
            _ = try await reader.sendLive(Endpoints.completeOnboarding(answers.profilePatch))
        } catch {
            self.error = error.settingsAPIError
            return false
        }
        if !answers.weightFollowsJournal, let kg = answers.weightKg {
            try? await logWeight(Endpoints.quickLog(.weight(kg, on: today)))
        }
        return true
    }
}
