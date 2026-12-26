import SwiftUI
import FadioFeatures

/// L'inscription : une question par écran, jamais de réponse décidée à la place de la personne, puis le plan
/// avec son calcul. Les questions sont celles des réglages (`Fadio/Plan`).
struct OnboardingView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var model = OnboardingModel(today: DayKey(date: .now, timeZone: .current),
                                               healthAvailable: HealthSyncHub.controller.isAvailable)
    @State private var didPrefill = false
    /// Au clavier, la valeur de départ de la roulette n'est plus proposée.
    @State private var isTyping = false
    @State private var isAskingHealth = false

    var body: some View {
        VStack(spacing: 0) {
            topBar
            ScrollView {
                VStack(alignment: .leading, spacing: FadioSpacing.m) { content }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(FadioSpacing.l)
            }
            .scrollBounceBehavior(.basedOnSize)
            .scrollDismissesKeyboard(.interactively)
            .id(model.step)
            .transition(stepTransition)
        }
        .background(Color.fadioBackground.ignoresSafeArea())
        .safeAreaInset(edge: .bottom) { bottomBar }
        .onAppear {
            // Une seule fois : revenir sur l'écran ne doit pas effacer ce qui a été répondu.
            guard !didPrefill else { return }
            didPrefill = true
            model.prefill(from: app.profile, appleFirstName: AppleGivenName.value)
        }
    }

    private var stepTransition: AnyTransition {
        if reduceMotion { return .opacity }
        return .asymmetric(insertion: .move(edge: model.isGoingBack ? .leading : .trailing).combined(with: .opacity), removal: .opacity)
    }

    // MARK: En-tête

    private var topBar: some View {
        HStack(spacing: FadioSpacing.xs) {
            Button {
                move { model.back() }
            } label: {
                Image(systemName: "chevron.left")
                    .font(.headline.weight(.heavy))
                    .foregroundStyle(Color.fadioVioletText)
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel(Text("action.back"))
            .opacity(model.isFirstStep ? 0 : 1)
            .disabled(model.isFirstStep || model.isWorking)
            GeometryReader { proxy in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.fadioTrack)
                    Capsule().fill(Color.fadioViolet).frame(width: proxy.size.width * model.progress)
                }
            }
            .frame(height: 6)
            .animation(reduceMotion ? nil : FadioMotion.smooth, value: model.progress)
            .accessibilityElement()
            .accessibilityLabel(Text("onboarding.progress \((model.path.firstIndex(of: model.step) ?? 0) + 1) \(model.path.count)"))
        }
        .padding(.leading, FadioSpacing.xs)
        .padding(.trailing, FadioSpacing.l)
    }

    // MARK: Questions

    @ViewBuilder
    private var content: some View {
        switch model.step {
        case .name:
            NameStep(model: model)
        case .goal:
            QuestionHeader("onboarding.goal.title")
            GoalQuestion(goal: $model.answers.goalType)
        case .health:
            HealthStep(model: model, isAsking: isAskingHealth)
        case .sex:
            QuestionHeader("onboarding.sex.title", subtitle: "onboarding.sex.subtitle")
            healthTag(.sex)
            SexQuestion(sex: $model.answers.sex)
        case .birthDate:
            QuestionHeader("onboarding.birthDate.title")
            healthTag(.birthDate)
            BirthDateWheel(birthDate: $model.answers.birthDate, today: model.today)
            if model.answers.isTooYoungToLose(today: model.today) {
                PlanGuard(title: "plan.minor", detail: Text("plan.minor.detail"), button: Text("plan.maintainInstead")) { model.switchToMaintain() }
            }
        case .height:
            QuestionHeader("onboarding.height.title")
            healthTag(.height)
            NumberWheel(spec: .height, value: $model.answers.heightCm, start: startValue ?? 170) { isTyping = $0 }
        case .weight:
            QuestionHeader("onboarding.weight.title", subtitle: "onboarding.weight.subtitle")
            healthTag(.weight)
            if model.answers.weightFollowsJournal {
                // Déjà pesé : le poids se change dans le journal.
                Text(verbatim: model.answers.weightKg.map { Format.kg($0) } ?? "—").font(.largeTitle.weight(.black))
                Text("settings.profile.weightFromJournal").font(.footnote).foregroundStyle(Color.fadioInk2)
            } else {
                NumberWheel(spec: .weight, value: $model.answers.weightKg, start: startValue ?? 70) { isTyping = $0 }
            }
        case .job:
            QuestionHeader("onboarding.job.title", subtitle: "onboarding.job.subtitle")
            JobQuestion(job: $model.answers.job)
        case .sessions:
            QuestionHeader("onboarding.sessions.title", subtitle: "onboarding.sessions.subtitle")
            NumberWheel(spec: .sessions, value: $model.answers.sessionsPerWeek.asDouble, start: WheelStart.sessions)
        case .steps:
            QuestionHeader("onboarding.steps.title", subtitle: "onboarding.steps.subtitle")
            healthTag(.steps)
            NumberWheel(spec: .steps, value: $model.answers.stepGoal.asDouble, start: WheelStart.steps) { isTyping = $0 }
            if let average = model.answers.healthAverageSteps {
                Text("onboarding.steps.average \(average.formatted())")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Color.fadioInk2)
                    .frame(maxWidth: .infinity)
            }
        case .target:
            TargetStep(model: model)
        case .plan:
            PlanStep(model: model)
        }
    }

    @ViewBuilder
    private func healthTag(_ field: OnboardingAnswers.HealthField) -> some View {
        if model.answers.fromHealth.contains(field) {
            Label("onboarding.fromHealth", systemImage: "heart.fill")
                .font(.footnote.weight(.heavy))
                .foregroundStyle(Color.fadioCoralText)
                .padding(.horizontal, FadioSpacing.s)
                .padding(.vertical, 6)
                .background(Color.fadioCoral.opacity(0.14), in: Capsule())
        }
    }

    // MARK: Bas d'écran

    private var bottomBar: some View {
        VStack(spacing: FadioSpacing.xs) {
            if let error = model.error {
                Text(verbatim: error.userMessage)
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Color.fadioCoralText)
                    .multilineTextAlignment(.center)
            }
            Button {
                Task { await primaryAction() }
            } label: {
                if model.isWorking || isAskingHealth {
                    ProgressView().tint(.white).accessibilityLabel(Text("state.loading"))
                } else {
                    primaryTitle
                }
            }
            .buttonStyle(.fadioPrimary)
            .disabled(!primaryEnabled)
            .accessibilityIdentifier("onboarding.continue")
            if model.step == .health {
                Button("onboarding.health.manual") {
                    model.healthChoice = .init(measures: false, workouts: false)
                    move { model.advance() }
                }
                .buttonStyle(.fadioSecondaryWide)
                .disabled(isAskingHealth)
                .accessibilityIdentifier("onboarding.health.manual")
            }
        }
        .padding(.horizontal, FadioSpacing.l)
        .padding(.top, FadioSpacing.xs)
        .padding(.bottom, FadioSpacing.xs)
        .background(Color.fadioBackground)
    }

    private var primaryTitle: Text {
        if let startLabel { return Text("onboarding.confirm \(startLabel)") }
        switch model.step {
        case .health: return Text("onboarding.health.connect")
        case .plan: return Text("onboarding.start")
        default: return Text("action.continue")
        }
    }

    private var primaryEnabled: Bool {
        if isAskingHealth { return false }
        if model.step == .health { return model.healthChoice.map { $0.measures || $0.workouts } ?? true }
        return model.canContinue || (startLabel != nil && !model.isWorking)
    }

    /// La valeur sur laquelle la roulette s'est ouverte, tant qu'on n'y a pas touché.
    private var startValue: Double? {
        switch model.step {
        case .height: WheelStart.height(model.answers.sex)
        case .weight: WheelStart.weight(model.answers.sex)
        case .sessions: WheelStart.sessions
        case .steps: WheelStart.steps
        default: nil
        }
    }

    /// Roulette pas touchée : le bouton dit la valeur (« C'est bien 170 cm »), pour qu'elle ne passe jamais en silence.
    private var startLabel: String? {
        guard !isTyping, let startValue else { return nil }
        switch model.step {
        case .height where model.answers.heightCm == nil: return Format.cm(startValue)
        case .weight where model.answers.weightKg == nil: return Format.kg(startValue)
        case .sessions where model.answers.sessionsPerWeek == nil: return String(localized: "onboarding.start.sessions \(Int(startValue))")
        case .steps where model.answers.stepGoal == nil: return String(localized: "onboarding.start.steps \(Int(startValue).formatted())")
        default: return nil
        }
    }

    private func primaryAction() async {
        guard let context = app.context else { return }
        if startLabel != nil, let startValue {
            switch model.step {
            case .height: model.answers.heightCm = startValue
            case .weight: model.answers.weightKg = startValue
            case .sessions: model.answers.sessionsPerWeek = Int(startValue)
            case .steps: model.answers.stepGoal = Int(startValue)
            default: break
            }
        }
        switch model.step {
        case .name:
            await model.saveName(using: context.reader, timeZone: .current, language: Locale.current.language.languageCode?.identifier)
            if model.error != nil || model.step == .name { Haptics.warning() }
        case .health:
            await connectHealth()
        case .plan:
            await finish(context)
        default:
            move { model.advance() }
        }
    }

    private func connectHealth() async {
        guard !isAskingHealth else { return }
        isAskingHealth = true
        defer { isAskingHealth = false }
        let choice = model.healthChoice ?? .init(measures: true, workouts: true)
        model.healthChoice = choice
        await HealthAccess.request(measures: choice.measures, workouts: choice.workouts, profile: choice.measures)
        if choice.measures {
            model.answers.apply(await HealthAccess.readProfile(today: model.today), today: model.today)
        }
        move { model.advance() }
    }

    private func finish(_ context: FadioContext) async {
        let saved = await model.finish(using: context.reader) { request in
            _ = try await app.enqueue(request, label: "weight")
        }
        guard saved else {
            Haptics.warning()
            return
        }
        Haptics.success()
        AppleGivenName.value = nil
        // La question Santé vient d'être posée : l'accueil ne la repose pas.
        if model.healthChoice != nil { HealthOfferMemory.setOffered(app.userID) }
        // La visite guidée suivra, une seule fois, à l'arrivée sur l'accueil.
        GuidedTourCenter.tour.scheduleAfterOnboarding()
        let choice = model.healthChoice
        await app.onboardingFinished()
        // La synchro ne démarre qu'ici : pendant les questions, elle aurait écrit un poids avant la réponse.
        if let choice { HealthAccess.activate(measures: choice.measures, workouts: choice.workouts, app: app) }
    }

    private func move(_ change: () -> Void) {
        Haptics.selection()
        isTyping = false
        withAnimation(reduceMotion ? nil : FadioMotion.smooth) { change() }
    }
}

/// Le prénom que donne Apple à la toute première connexion, gardé jusqu'à la fin de l'inscription.
enum AppleGivenName {
    private static let key = "appleGivenName"
    static var value: String? {
        get { UserDefaults.standard.string(forKey: key) }
        set { UserDefaults.standard.set(newValue, forKey: key) }
    }
}

// MARK: Prénom et pseudo

private struct NameStep: View {
    @Environment(AppModel.self) private var app
    let model: OnboardingModel
    @State private var firstName = ""
    @State private var username = ""

    var body: some View {
        QuestionHeader("onboarding.name.title", subtitle: "onboarding.name.subtitle")
        VStack(alignment: .leading, spacing: FadioSpacing.xs) {
            Text("onboarding.name.first")
                .font(.subheadline.weight(.heavy))
                .foregroundStyle(Color.fadioInk)
            TextField("onboarding.name.first", text: $firstName)
                .textContentType(.givenName)
                .submitLabel(.next)
                .modifier(SignInFieldStyle())
                .onChange(of: firstName) { _, name in
                    if name != model.answers.firstName { model.setFirstName(name) }
                }
        }
        VStack(alignment: .leading, spacing: FadioSpacing.xs) {
            Text("onboarding.name.username")
                .font(.subheadline.weight(.heavy))
                .foregroundStyle(Color.fadioInk)
            TextField("onboarding.name.username", text: $username)
                .textContentType(.username)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .modifier(SignInFieldStyle())
                .onChange(of: username) { _, typed in
                    let name = UsernameRules.normalized(typed)
                    if name != typed { username = name }
                    if name != model.answers.username { model.setUsername(name) }
                }
            state
                .font(.footnote.weight(.semibold))
            Text("onboarding.name.username.help")
                .font(.footnote)
                .foregroundStyle(Color.fadioInk2)
                .fixedSize(horizontal: false, vertical: true)
        }
        .onChange(of: model.answers.username) { _, name in
            if name != username { username = name }
        }
        .onAppear(perform: copyAnswers)
        .onChange(of: model.answers.firstName) { copyAnswers() }
        .task(id: model.answers.username) {
            // On attend la fin de la frappe avant de demander au serveur.
            try? await Task.sleep(for: .milliseconds(400))
            guard !Task.isCancelled, let reader = app.context?.reader else { return }
            await model.checkUsername(using: reader)
        }
    }

    private func copyAnswers() {
        if firstName != model.answers.firstName { firstName = model.answers.firstName }
        if username != model.answers.username { username = model.answers.username }
    }

    @ViewBuilder
    private var state: some View {
        switch model.usernameState {
        case .available:
            Label("onboarding.name.available", systemImage: "checkmark.circle.fill").foregroundStyle(Color.fadioSuccessText)
        case .taken:
            Label("onboarding.name.taken", systemImage: "exclamationmark.circle").foregroundStyle(Color.fadioCoralText)
        case .checking:
            Text("onboarding.name.checking").foregroundStyle(Color.fadioInk2)
        case .incomplete, .unknown:
            Text("settings.issue.username").foregroundStyle(Color.fadioInk2)
        }
    }
}

// MARK: Santé

private struct HealthStep: View {
    let model: OnboardingModel
    let isAsking: Bool
    @ScaledMetric(relativeTo: .largeTitle) private var mascotSize: CGFloat = 130

    private var choice: Binding<OnboardingModel.HealthChoice> {
        Binding(get: { model.healthChoice ?? .init(measures: true, workouts: true) }, set: { model.healthChoice = $0 })
    }

    var body: some View {
        MascotView(pose: .thumbs, size: min(mascotSize, 180))
            .frame(maxWidth: .infinity)
        QuestionHeader("onboarding.healthStep.title", subtitle: "onboarding.healthStep.subtitle")
        FadioCard {
            HealthToggle(title: "onboarding.healthStep.measures", detail: "onboarding.healthStep.measures.detail", symbol: "figure.walk",
                         isOn: choice.measures)
            Divider().overlay(Color.fadioLine)
            HealthToggle(title: "onboarding.healthStep.workouts", detail: "onboarding.healthStep.workouts.detail", symbol: "dumbbell.fill",
                         isOn: choice.workouts)
        }
        .disabled(isAsking)
    }
}

// MARK: Poids visé et rythme

private struct TargetStep: View {
    @Environment(AppModel.self) private var app
    @Bindable var model: OnboardingModel

    private var goal: GoalType { model.answers.goalType ?? .maintain }

    var body: some View {
        QuestionHeader("onboarding.target.title")
        if model.canLose() {
            FadioCard {
                HStack {
                    Text("onboarding.target.today").foregroundStyle(Color.fadioInk)
                    Spacer(minLength: FadioSpacing.xs)
                    Text(verbatim: model.answers.weightKg.map { Format.kg($0) } ?? "—")
                        .fontWeight(.heavy)
                        .foregroundStyle(Color.fadioInk2)
                }
                .frame(minHeight: 44)
                .accessibilityElement(children: .combine)
                Divider().overlay(Color.fadioLine)
                QuestionRow(title: "onboarding.goal.target", answer: model.answers.targetWeightKg.map { Format.kg($0) },
                            question: "plan.target.title", value: $model.answers.targetWeightKg, isValid: isValid) {
                    TargetWheel(goal: goal, currentKg: model.answers.weightKg, heightCm: model.answers.heightCm, target: $0)
                }
            }
            if model.answers.targetWeightKg != nil {
                FadioSectionHeader("plan.pace.title")
                PaceCards(paces: model.paces, weeklyKg: $model.answers.weeklyKg, targetKg: model.answers.targetWeightKg,
                          today: model.today, retry: load, onMaintain: { model.switchToMaintain() })
            }
        } else {
            PlanGuard(title: "plan.noRoom", detail: Text("plan.noRoom.detail"), button: Text("plan.maintainInstead")) { model.switchToMaintain() }
        }
        // Une vue sans taille porte le calcul : il suit le poids visé.
        Color.clear
            .frame(height: 0)
            .task(id: model.answers.targetWeightKg) { await load() }
    }

    private func isValid(_ target: Double?) -> Bool {
        guard let target else { return false }
        return PlanRules.targetProblem(goal: goal, targetKg: target, currentKg: model.answers.weightKg, heightCm: model.answers.heightCm) == nil
    }

    private func load() async {
        guard let reader = app.context?.reader else { return }
        await model.loadPaces(using: reader)
    }
}

// MARK: Le plan

private struct PlanStep: View {
    @Environment(AppModel.self) private var app
    let model: OnboardingModel

    var body: some View {
        QuestionHeader("onboarding.plan.yours \(model.answers.trimmedFirstName)")
        // Une pile et pas un `Group` : la tâche y resterait attachée à chaque état et repartirait sans fin.
        VStack(alignment: .leading, spacing: FadioSpacing.m) {
            switch model.plan {
            case .idle, .loading:
                PlanComputing()
            case .failed(let error):
                PlanFailure(error: error, retry: load)
            case .loaded(let preview):
                PlanSummary(preview: preview, goal: model.answers.goalType ?? .maintain, targetKg: model.answers.targetWeightKg, today: model.today)
                if !preview.canSave { PlanProblems(problems: preview.problems) }
            }
        }
        .task { await load() }
    }

    private func load() async {
        guard let reader = app.context?.reader else { return }
        await model.loadPlan(using: reader)
    }
}
