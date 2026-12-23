import SwiftUI
import FadioCore
import FadioFeatures

/// L'onboarding (prototype : `obHTML`) : trois écrans d'accueil avec la mascotte, le corps, le cap, puis
/// « Ton plan est prêt ». Les champs envoyés à l'API sont ceux d'`OnboardingModel` (profil, puis plan).
struct OnboardingView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var model = OnboardingModel()
    @State private var didPrefill = false

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                OnboardingProgress(step: model.stepNumber, count: OnboardingModel.stepCount)
                    .padding(.horizontal, FadioSpacing.l)
                    .padding(.top, FadioSpacing.xs)
                Group {
                    switch model.step {
                    case .welcome:
                        IntroPage(pose: .hello, titleKey: "onboarding.intro.welcome.title", bodyKey: "onboarding.intro.welcome.body")
                    case .logging:
                        IntroPage(pose: .letsgo, titleKey: "onboarding.intro.log.title", bodyKey: "onboarding.intro.log.body")
                    case .friends:
                        IntroPage(pose: .celebrate, titleKey: "onboarding.intro.friends.title", bodyKey: "onboarding.intro.friends.body")
                    case .body:
                        BodyStep(model: model)
                    case .goal:
                        GoalStep(model: model)
                    case .done:
                        DoneStep(model: model)
                    }
                }
                .id(model.step)
                .transition(stepTransition)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .background(Color.fadioBackground)
            .toolbar(.hidden, for: .navigationBar)
            .safeAreaInset(edge: .bottom) { bottomBar }
        }
        .onAppear {
            // Une seule fois : revenir sur l'écran ne doit pas effacer ce qui a été réglé.
            guard !didPrefill else { return }
            didPrefill = true
            model.prefill(from: app.profile)
        }
    }

    private var stepTransition: AnyTransition {
        if reduceMotion { return AnyTransition.opacity }
        return AnyTransition.asymmetric(insertion: AnyTransition.move(edge: .trailing).combined(with: AnyTransition.opacity),
                                        removal: AnyTransition.opacity)
    }

    @ViewBuilder
    private var bottomBar: some View {
        VStack(spacing: FadioSpacing.xs) {
            if let error = model.saveError {
                Text(verbatim: error)
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Color.fadioCoralText)
                    .multilineTextAlignment(.center)
            }
            ViewThatFits(in: .horizontal) {
                HStack(spacing: FadioSpacing.xs) { buttons }
                VStack(spacing: FadioSpacing.xs) { buttons }
            }
        }
        .padding(.horizontal, FadioSpacing.l)
        .padding(.top, FadioSpacing.s)
        .padding(.bottom, FadioSpacing.xs)
        .background(Color.fadioBackground)
    }

    @ViewBuilder
    private var buttons: some View {
        if model.step == .welcome {
            Button("onboarding.skipIntro") { move { model.skipIntro() } }
                .buttonStyle(.fadioSecondary)
        } else if model.step != .done {
            Button("action.back") { move { model.back() } }
                .buttonStyle(.fadioSecondary)
                .disabled(model.isSaving)
        }
        Button {
            Task { await primaryAction() }
        } label: {
            Group {
                if model.isSaving {
                    ProgressView()
                        .tint(.white)
                        .accessibilityLabel(Text("state.loading"))
                } else {
                    Text(primaryKey)
                }
            }
        }
        .buttonStyle(.fadioPrimary)
        .disabled(!primaryEnabled)
    }

    private var primaryKey: LocalizedStringKey {
        switch model.step {
        case .goal: return "onboarding.goal.save"
        case .done: return "onboarding.letsGo"
        default: return "action.continue"
        }
    }

    private var primaryEnabled: Bool {
        switch model.step {
        case .body: return model.bodyIsComplete
        case .goal: return model.canSave
        default: return !model.isSaving
        }
    }

    private func primaryAction() async {
        switch model.step {
        case .goal:
            if await model.save(api: app.api) {
                Haptics.success()
            } else {
                Haptics.warning()
            }
        case .done:
            // La visite guidée suivra, une seule fois, à l'arrivée sur l'accueil.
            GuidedTourCenter.tour.scheduleAfterOnboarding()
            await app.onboardingFinished()
        default:
            move { model.advance() }
        }
    }

    private func move(_ change: () -> Void) {
        Haptics.selection()
        withAnimation(reduceMotion ? nil : FadioMotion.smooth) { change() }
    }
}

/// La barre d'étapes en haut (une capsule par étape).
private struct OnboardingProgress: View {
    let step: Int
    let count: Int

    var body: some View {
        HStack(spacing: 5) {
            ForEach(1...count, id: \.self) { index in
                Capsule()
                    .fill(index <= step ? Color.fadioViolet : Color.fadioTrack)
                    .frame(height: 4)
            }
        }
        .padding(.vertical, FadioSpacing.xs)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("onboarding.progress \(step) \(count)"))
    }
}

/// Un écran d'accueil : la mascotte, un titre, une phrase.
private struct IntroPage: View {
    let pose: MascotPose
    let titleKey: LocalizedStringKey
    let bodyKey: LocalizedStringKey
    @ScaledMetric(relativeTo: .largeTitle) private var mascotSize: CGFloat = 200

    var body: some View {
        ScrollView {
            VStack(spacing: FadioSpacing.m) {
                MascotView(pose: pose, size: min(mascotSize, 260))
                    .padding(.top, FadioSpacing.xl)
                Text(titleKey)
                    .font(.largeTitle.weight(.black))
                    .foregroundStyle(.fadioInk)
                    .multilineTextAlignment(.center)
                    .accessibilityAddTraits(.isHeader)
                Text(bodyKey)
                    .font(.body.weight(.semibold))
                    .foregroundStyle(.fadioInk2)
                    .multilineTextAlignment(.center)
            }
            .frame(maxWidth: .infinity)
            .padding(.horizontal, FadioSpacing.l)
        }
        .scrollBounceBehavior(.basedOnSize)
    }
}

/// Une réponse à choisir (carte blanche, contour violet une fois choisie).
private struct OnboardingChoice: View {
    let titleKey: LocalizedStringKey
    var detailKey: LocalizedStringKey?
    let isSelected: Bool
    let action: () -> Void

    private var checkSymbol: String { isSelected ? "checkmark.circle.fill" : "circle" }

    var body: some View {
        Button {
            Haptics.selection()
            action()
        } label: {
            HStack(spacing: FadioSpacing.s) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(titleKey)
                        .font(.headline)
                        .foregroundStyle(.fadioInk)
                    if let detailKey {
                        Text(detailKey)
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(.fadioInk2)
                    }
                }
                Spacer(minLength: FadioSpacing.xs)
                Image(systemName: checkSymbol)
                    .font(.title3)
                    .foregroundStyle(isSelected ? Color.fadioViolet : Color.fadioInk3)
                    .accessibilityHidden(true)
            }
            .padding(FadioSpacing.m)
            .frame(maxWidth: .infinity, minHeight: 56, alignment: .leading)
            .background(isSelected ? Color.fadioViolet.opacity(0.08) : Color.fadioSurface,
                        in: RoundedRectangle(cornerRadius: FadioRadius.card, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: FadioRadius.card, style: .continuous)
                    .strokeBorder(isSelected ? Color.fadioViolet : Color.clear, lineWidth: 2)
            }
            .fadioShadow()
            .contentShape(RoundedRectangle(cornerRadius: FadioRadius.card, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? [.isSelected] : [])
    }
}

/// Un titre d'étape et sa phrase.
private struct StepHeader: View {
    let titleKey: LocalizedStringKey
    let subtitleKey: LocalizedStringKey

    var body: some View {
        VStack(alignment: .leading, spacing: FadioSpacing.xxs) {
            Text(titleKey)
                .font(.largeTitle.weight(.black))
                .foregroundStyle(.fadioInk)
                .accessibilityAddTraits(.isHeader)
            Text(subtitleKey)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.fadioInk2)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Une ligne de réglage dans une carte : libellé et valeur, puis le contrôle (Stepper, Picker…).
private struct SettingRow<Value: View>: View {
    let titleKey: LocalizedStringKey
    @ViewBuilder let value: () -> Value

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack {
                Text(titleKey).foregroundStyle(.fadioInk)
                Spacer(minLength: FadioSpacing.xs)
                value()
            }
            VStack(alignment: .leading, spacing: FadioSpacing.xxs) {
                Text(titleKey).foregroundStyle(.fadioInk)
                value()
            }
        }
        .font(.body.weight(.semibold))
        .frame(minHeight: 44)
    }
}

private struct BodyStep: View {
    @Bindable var model: OnboardingModel

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: FadioSpacing.m) {
                StepHeader(titleKey: "onboarding.body.title", subtitleKey: "onboarding.changeLater")

                FadioSectionHeader("onboarding.body.sex")
                VStack(spacing: FadioSpacing.xs) {
                    OnboardingChoice(titleKey: "sex.female", isSelected: model.sex == .female) { model.sex = .female }
                    OnboardingChoice(titleKey: "sex.male", isSelected: model.sex == .male) { model.sex = .male }
                    OnboardingChoice(titleKey: "sex.other", isSelected: model.sex == .other) { model.sex = .other }
                }

                FadioCard {
                    DatePicker("onboarding.body.birthDate", selection: $model.birthDate, in: model.birthDateRange, displayedComponents: .date)
                        .font(.body.weight(.semibold))
                        .foregroundStyle(.fadioInk)
                        .frame(minHeight: 44)
                    Divider().overlay(Color.fadioLine)
                    Stepper(value: $model.heightCm, in: OnboardingModel.heightRange, step: 1) {
                        SettingRow(titleKey: "onboarding.body.height") {
                            Text(verbatim: Format.cm(model.heightCm)).monospacedDigit().foregroundStyle(.fadioVioletText)
                        }
                    }
                    Divider().overlay(Color.fadioLine)
                    Stepper(value: $model.weightKg, in: OnboardingModel.weightRange, step: 0.5) {
                        SettingRow(titleKey: "onboarding.body.weight") {
                            Text(verbatim: Format.kg(model.weightKg)).monospacedDigit().foregroundStyle(.fadioVioletText)
                        }
                    }
                }

                FadioCard {
                    SettingRow(titleKey: "onboarding.body.activity") {
                        Picker("onboarding.body.activity", selection: $model.activity) {
                            ForEach(ActivityLevel.allCases, id: \.self) { level in
                                Text(level.titleKey).tag(level)
                            }
                        }
                        .pickerStyle(.menu)
                        .tint(Color.fadioVioletText)
                    }
                    Divider().overlay(Color.fadioLine)
                    Stepper(value: $model.trainingDaysPerWeek, in: 0...7) {
                        SettingRow(titleKey: "onboarding.body.trainingDays") {
                            Text(model.trainingDaysPerWeek, format: .number).monospacedDigit().foregroundStyle(.fadioVioletText)
                        }
                    }
                }

                Text("onboarding.body.why")
                    .font(.footnote)
                    .foregroundStyle(.fadioInk2)
            }
            .padding(FadioSpacing.l)
        }
    }
}

private struct GoalStep: View {
    @Environment(AppModel.self) private var app
    @Bindable var model: OnboardingModel

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: FadioSpacing.m) {
                StepHeader(titleKey: "onboarding.goal.title", subtitleKey: "onboarding.changeLater")

                VStack(spacing: FadioSpacing.xs) {
                    OnboardingChoice(titleKey: "goal.lose", detailKey: "onboarding.goal.lose.detail",
                                     isSelected: model.goalType == .lose) { select(.lose) }
                    OnboardingChoice(titleKey: "goal.maintain", detailKey: "onboarding.goal.maintain.detail",
                                     isSelected: model.goalType == .maintain) { select(.maintain) }
                    OnboardingChoice(titleKey: "goal.gain", detailKey: "onboarding.goal.gain.detail",
                                     isSelected: model.goalType == .gain) { select(.gain) }
                }

                FadioCard {
                    if model.goalType != .maintain {
                        Stepper(value: $model.targetWeightKg, in: OnboardingModel.weightRange, step: 0.5) {
                            SettingRow(titleKey: "onboarding.goal.target") {
                                Text(verbatim: Format.kg(model.targetWeightKg)).monospacedDigit().foregroundStyle(.fadioVioletText)
                            }
                        }
                        Divider().overlay(Color.fadioLine)
                        SettingRow(titleKey: "onboarding.goal.pace") {
                            Picker("onboarding.goal.pace", selection: $model.weeklyKg) {
                                ForEach(GoalPlanEditorModel.paceOptions(including: model.weeklyKg), id: \.self) { kg in
                                    Text("onboarding.goal.pace.perWeek \(Format.kg(kg))").tag(kg)
                                }
                            }
                            .pickerStyle(.menu)
                            .tint(Color.fadioVioletText)
                        }
                        Divider().overlay(Color.fadioLine)
                    }
                    Stepper(value: $model.stepGoal, in: 2000...30000, step: 500) {
                        SettingRow(titleKey: "onboarding.goal.steps") {
                            Text(model.stepGoal, format: .number).monospacedDigit().foregroundStyle(.fadioVioletText)
                        }
                    }
                }

                FadioSectionHeader("onboarding.plan.title")
                FadioCard(style: .tinted(.fadioViolet)) {
                    PlanPreviewView(state: model.preview) {
                        await model.refreshPreview(api: app.api)
                    }
                }
                Text("onboarding.plan.footer")
                    .font(.footnote)
                    .foregroundStyle(.fadioInk2)
            }
            .padding(FadioSpacing.l)
        }
        // Le plan suit chaque réglage ; on attend que la personne s'arrête un instant.
        .task(id: model.draft) {
            try? await Task.sleep(for: .milliseconds(400))
            guard !Task.isCancelled else { return }
            await model.refreshPreview(api: app.api)
        }
    }

    private func select(_ goal: GoalType) {
        model.goalType = goal
        model.goalChanged()
    }
}

private struct PlanPreviewView: View {
    let state: OnboardingModel.PreviewState
    let retry: () async -> Void

    var body: some View {
        switch state {
        case .idle, .loading:
            HStack(spacing: FadioSpacing.xs) {
                ProgressView()
                Text("onboarding.plan.computing").foregroundStyle(.fadioInk2)
            }
            .frame(minHeight: 44)
            .accessibilityElement(children: .combine)
        case .failed(let message):
            VStack(alignment: .leading, spacing: FadioSpacing.xs) {
                Text(verbatim: message).foregroundStyle(.fadioInk)
                Button("action.retry") { Task { await retry() } }
                    .buttonStyle(.fadioSecondary)
            }
        case .loaded(let preview):
            if let kcal = preview.plan?.settingsPatch?.kcalInGoal ?? preview.plan?.kcalInGoal {
                PlanLine(titleKey: "plan.kcal", value: Format.whole(kcal), emphasized: true)
            }
            if let targets = preview.plan?.settingsPatch {
                if let protein = targets.proteinGoal { PlanLine(titleKey: "plan.protein", value: Format.grams(protein)) }
                if let carbs = targets.carbsGoal { PlanLine(titleKey: "plan.carbs", value: Format.grams(carbs)) }
                if let fat = targets.fatGoal { PlanLine(titleKey: "plan.fat", value: Format.grams(fat)) }
            }
            if let eta = preview.pace?.etaDate.flatMap(DayKey.init), let date = Calendar.current.date(from: DateComponents(year: eta.year, month: eta.month, day: eta.day)) {
                LabeledContent("plan.eta") { Text(date, format: .dateTime.day().month(.wide).year()) }
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.fadioInk)
            }
            ForEach(Array(preview.issueMessages().enumerated()), id: \.offset) { item in
                Label {
                    Text(verbatim: item.element.message).foregroundStyle(.fadioInk)
                } icon: {
                    Image(systemName: "exclamationmark.circle").foregroundStyle(Color.fadioCoralText)
                }
                .font(.subheadline)
            }
        }
    }
}

private struct PlanLine: View {
    let titleKey: LocalizedStringKey
    let value: String
    var emphasized = false

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(titleKey)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.fadioInk2)
            Spacer(minLength: FadioSpacing.xs)
            Text(verbatim: value)
                .font(emphasized ? .title2.weight(.black) : .headline)
                .monospacedDigit()
                .foregroundStyle(emphasized ? Color.fadioVioletText : Color.fadioInk)
        }
        .accessibilityElement(children: .combine)
    }
}

/// La fin : « Ton plan est prêt », la mascotte qui célèbre, l'apport du jour et les premiers pas.
private struct DoneStep: View {
    let model: OnboardingModel
    @ScaledMetric(relativeTo: .largeTitle) private var mascotSize: CGFloat = 160

    var body: some View {
        ScrollView {
            VStack(spacing: FadioSpacing.m) {
                MascotView(pose: .celebrate, size: min(mascotSize, 220))
                    .padding(.top, FadioSpacing.l)
                Text("onboarding.end.title")
                    .font(.largeTitle.weight(.black))
                    .foregroundStyle(.fadioInk)
                    .multilineTextAlignment(.center)
                    .accessibilityAddTraits(.isHeader)
                if let kcal = model.savedPreview?.plan?.settingsPatch?.kcalInGoal ?? model.savedPreview?.plan?.kcalInGoal {
                    FadioCard {
                        Text("onboarding.end.kcal")
                            .font(.subheadline.weight(.bold))
                            .foregroundStyle(.fadioInk2)
                        Text("onboarding.end.kcalValue \(Format.whole(kcal))")
                            .font(.system(.largeTitle, design: .rounded).weight(.black))
                            .monospacedDigit()
                            .foregroundStyle(.fadioInk)
                        if let protein = model.savedPreview?.plan?.settingsPatch?.proteinGoal {
                            Text("onboarding.end.protein \(Format.grams(protein))")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(.fadioInk2)
                        }
                    }
                    .accessibilityElement(children: .combine)
                }
                Text("onboarding.end.firstSteps")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(.fadioInk2)
                    .multilineTextAlignment(.center)
            }
            .frame(maxWidth: .infinity)
            .padding(.horizontal, FadioSpacing.l)
        }
        .scrollBounceBehavior(.basedOnSize)
    }
}

extension ActivityLevel {
    var titleKey: LocalizedStringKey {
        switch self {
        case .sedentary: "activity.sedentary"
        case .light: "activity.light"
        case .moderate: "activity.moderate"
        case .active: "activity.active"
        case .athlete: "activity.athlete"
        }
    }
}
