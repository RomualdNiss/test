import Foundation

/// Ce que Santé sait déjà de la personne (chaque champ peut manquer).
public struct HealthProfile: Equatable, Sendable {
    public var sex: Sex?
    public var birthDate: DayKey?
    public var heightCm: Double?
    public var weightKg: Double?
    public var averageSteps: Int?

    public init(sex: Sex? = nil, birthDate: DayKey? = nil, heightCm: Double? = nil, weightKg: Double? = nil, averageSteps: Int? = nil) {
        self.sex = sex
        self.birthDate = birthDate
        self.heightCm = heightCm
        self.weightKg = weightKg
        self.averageSteps = averageSteps
    }
}

/// Les réponses de l'inscription. Rien n'est répondu d'avance : `nil` veut dire « pas encore demandé »,
/// et « Continuer » reste gris tant que la question n'a pas sa réponse.
public struct OnboardingAnswers: Equatable, Sendable {
    public enum Step: String, CaseIterable, Sendable {
        case name, goal, health, sex, birthDate, height, weight, job, sessions, steps, target, plan
    }

    /// Un champ que Santé a rempli, pour le dire à l'écran.
    public enum HealthField: Hashable, Sendable { case sex, birthDate, height, weight, steps }

    public var firstName = ""
    public var username = ""
    public var goalType: GoalType? { didSet { if goalType != oldValue { goalChanged() } } }
    public var sex: Sex? { didSet { forget(.sex, sex != oldValue) } }
    public var birthDate: DayKey? { didSet { forget(.birthDate, birthDate != oldValue) } }
    public var heightCm: Double? { didSet { forget(.height, heightCm != oldValue) } }
    public var weightKg: Double? {
        didSet {
            forget(.weight, weightKg != oldValue)
            if targetProblem == .wrongSide { targetWeightKg = nil }
        }
    }
    public var job: ActivityLevel?
    public var sessionsPerWeek: Int?
    public var stepGoal: Int? { didSet { forget(.steps, stepGoal != oldValue) } }
    public var targetWeightKg: Double?
    public var weeklyKg: Double?
    public private(set) var fromHealth: Set<HealthField> = []
    /// La moyenne de Santé, montrée sous la roulette des pas.
    public private(set) var healthAverageSteps: Int?

    /// Vrai quand le poids du profil suit déjà une pesée : il ne s'écrit plus que par le journal.
    public private(set) var weightFollowsJournal = false

    public init() {}

    // MARK: Parcours

    /// Les écrans à traverser. « Rester en forme » n'a ni poids visé ni rythme.
    public func path(healthAvailable: Bool) -> [Step] {
        Step.allCases.filter { step in
            switch step {
            case .health: return healthAvailable
            case .target: return goalType != .maintain
            default: return true
            }
        }
    }

    /// La question a sa réponse.
    public func isAnswered(_ step: Step, today: DayKey) -> Bool {
        switch step {
        case .name: return !trimmedFirstName.isEmpty && UsernameRules.isValid(username)
        case .goal: return goalType != nil
        case .health: return true
        case .sex: return sex != nil
        case .birthDate: return birthDate != nil && !isTooYoungToLose(today: today)
        case .height: return heightCm != nil
        case .weight: return weightKg != nil
        case .job: return job != nil
        case .sessions: return sessionsPerWeek != nil
        case .steps: return stepGoal != nil
        case .target: return goalType == .maintain || (targetWeightKg != nil && targetProblem == nil && weeklyKg != nil)
        case .plan: return Step.allCases.allSatisfy { $0 == .plan || $0 == .health || isAnswered($0, today: today) }
        }
    }

    public var trimmedFirstName: String { firstName.trimmingCharacters(in: .whitespacesAndNewlines) }

    /// Avant 18 ans, l'app ne propose pas de perdre du poids.
    public func isTooYoungToLose(today: DayKey) -> Bool {
        goalType == .lose && PlanRules.isMinor(birthDate: birthDate, today: today)
    }

    public var targetProblem: PlanRules.TargetProblem? {
        guard let goalType, let targetWeightKg else { return nil }
        return PlanRules.targetProblem(goal: goalType, targetKg: targetWeightKg, currentKg: weightKg, heightCm: heightCm)
    }

    /// Un poids visé pour perdre n'a pas de sens pour prendre : il se redemande.
    private mutating func goalChanged() {
        if goalType == .maintain || targetProblem != nil {
            targetWeightKg = nil
            weeklyKg = nil
        }
    }

    // MARK: Préremplir

    /// Reprend ce que le profil sait déjà (inscription commencée sur le site, ou reprise plus tard).
    public mutating func prefill(from profile: UserProfile?, appleFirstName: String? = nil) {
        // Le nom affiché n'est pas repris : à la création, le serveur le tire de l'adresse e-mail.
        firstName = [profile?.firstName, appleFirstName].compactMap { $0 }.first { !$0.isEmpty } ?? firstName
        guard let profile else { return }
        if let value = profile.sexValue, value != .unknown { sex = value }
        birthDate = profile.birthDay ?? birthDate
        heightCm = MeasuredValues.present(profile.heightCm) ?? heightCm
        weightKg = MeasuredValues.present(profile.currentWeightKg) ?? weightKg
        weightFollowsJournal = profile.weightFollowsJournal
        // Un prénom enregistré veut dire que le premier écran a déjà été validé : son pseudo a été choisi.
        // Sinon, celui du serveur vient de l'adresse e-mail et ne se montre pas.
        if let name = profile.firstName, !name.isEmpty, let chosen = profile.username { username = UsernameRules.normalized(chosen) }
    }

    /// Reprend ce que Santé connaît, sans toucher à ce qui est déjà répondu.
    public mutating func apply(_ health: HealthProfile, today: DayKey) {
        var filled: Set<HealthField> = []
        if sex == nil, let value = health.sex { sex = value; filled.insert(.sex) }
        if birthDate == nil, let day = health.birthDate, PlanRules.birthDateRange(today: today).contains(day) {
            birthDate = day
            filled.insert(.birthDate)
        }
        if heightCm == nil, let height = health.heightCm?.rounded(), PlanRules.heightRange.contains(Int(height)) {
            heightCm = height
            filled.insert(.height)
        }
        if weightKg == nil, let weight = health.weightKg, PlanRules.weightRange.contains(weight) {
            weightKg = (weight * 10).rounded() / 10
            filled.insert(.weight)
        }
        if let average = health.averageSteps {
            healthAverageSteps = average
            if stepGoal == nil {
                stepGoal = min(max(average, PlanRules.stepRange.lowerBound), PlanRules.stepRange.upperBound)
                filled.insert(.steps)
            }
        }
        // En dernier : chaque réponse posée au-dessus efface sa propre marque.
        fromHealth.formUnion(filled)
    }

    private mutating func forget(_ field: HealthField, _ changed: Bool) {
        if changed { fromHealth.remove(field) }
    }

    // MARK: Envois

    /// Le brouillon du plan ; `weekly` essaie un autre rythme. `nil` tant qu'il manque une réponse.
    public func draft(weekly: Double? = nil) -> GoalPlanDraft? {
        guard let goalType, let sex, let birthDate, let heightCm, let weightKg, let job, let sessionsPerWeek, let stepGoal else { return nil }
        var draft = GoalPlanDraft(
            goalType: goalType,
            body: .init(sex: sex, birthDate: birthDate, heightCm: heightCm, currentWeightKg: weightFollowsJournal ? nil : weightKg,
                        activityLevel: job, trainingDaysPerWeek: sessionsPerWeek),
            stepGoal: stepGoal,
            // Dit en toutes lettres : sans lui, le serveur gardait les 3 200 kcal d'usine du compte neuf.
            calorieMode: .auto,
            energyPlan: .init(macroMode: EnergyPlan.suggestedMacros)
        )
        guard goalType != .maintain else { return draft }
        guard let targetWeightKg, targetProblem == nil, let pace = weekly ?? weeklyKg else { return nil }
        draft.targetWeightKg = targetWeightKg
        draft.pace = .init(mode: .weekly, weeklyKg: pace)
        return draft
    }

    /// Le nom, dès le premier écran : le serveur dit tout de suite si le pseudo est pris.
    public func namePatch(timeZone: TimeZone, language: String?) -> ProfilePatch {
        ProfilePatch(displayName: trimmedFirstName, timezone: timeZone.identifier, language: language,
                     username: username, firstName: trimmedFirstName)
    }

    /// Le corps et le cap, pour finir l'inscription. Un poids qui suit déjà le journal ne s'écrit pas ici.
    public var profilePatch: ProfilePatch {
        ProfilePatch(sex: sex, birthDate: birthDate, heightCm: heightCm, currentWeightKg: weightFollowsJournal ? nil : weightKg,
                     goalType: goalType, activityLevel: job, trainingDaysPerWeek: sessionsPerWeek)
    }
}
