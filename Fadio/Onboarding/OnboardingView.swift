import SwiftUI
import FadioCore

struct OnboardingView: View {
    @Environment(AppModel.self) private var app
    @State private var model = OnboardingModel()
    @State private var didPrefill = false

    var body: some View {
        NavigationStack {
            Group {
                switch model.step {
                case .body: BodyStep(model: model)
                case .goal: GoalStep(model: model)
                }
            }
            .navigationTitle(model.step == .body ? Text("onboarding.body.title") : Text("onboarding.goal.title"))
            .toolbar {
                if model.step == .goal {
                    ToolbarItem(placement: .topBarLeading) {
                        Button("action.back") { model.step = .body }
                    }
                }
            }
            .safeAreaInset(edge: .bottom) { bottomBar }
        }
        .onAppear {
            // Une seule fois : revenir sur l'écran ne doit pas effacer ce qui a été réglé.
            guard !didPrefill else { return }
            didPrefill = true
            model.prefill(from: app.profile)
        }
    }

    @ViewBuilder
    private var bottomBar: some View {
        VStack(spacing: 8) {
            if let error = model.saveError {
                Text(verbatim: error).font(.footnote).foregroundStyle(Color("Coral"))
            }
            Button {
                Task {
                    if model.step == .body {
                        model.step = .goal
                    } else if await model.save(api: app.api) {
                        await app.onboardingFinished()
                    }
                }
            } label: {
                Group {
                    if model.isSaving {
                        ProgressView()
                    } else if model.step == .body {
                        Text("action.continue")
                    } else {
                        Text("onboarding.goal.save")
                    }
                }
                .frame(maxWidth: .infinity, minHeight: 44)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .disabled(model.step == .body ? !model.bodyIsComplete : !model.canSave)
        }
        .padding()
        .background(.bar)
    }
}

private struct BodyStep: View {
    @Bindable var model: OnboardingModel

    var body: some View {
        Form {
            Section {
                Picker("onboarding.body.sex", selection: $model.sex) {
                    Text("onboarding.body.sex.choose").tag(Sex?.none)
                    Text("sex.female").tag(Sex?.some(.female))
                    Text("sex.male").tag(Sex?.some(.male))
                    Text("sex.other").tag(Sex?.some(.other))
                }
                DatePicker("onboarding.body.birthDate", selection: $model.birthDate, in: model.birthDateRange, displayedComponents: .date)
            } footer: {
                Text("onboarding.body.why")
            }

            Section {
                Stepper(value: $model.heightCm, in: OnboardingModel.heightRange, step: 1) {
                    LabeledContent("onboarding.body.height") {
                        Text(verbatim: Format.cm(model.heightCm))
                    }
                }
                Stepper(value: $model.weightKg, in: OnboardingModel.weightRange, step: 0.5) {
                    LabeledContent("onboarding.body.weight") {
                        Text(verbatim: Format.kg(model.weightKg))
                    }
                }
            }

            Section {
                Picker("onboarding.body.activity", selection: $model.activity) {
                    ForEach(ActivityLevel.allCases, id: \.self) { level in
                        Text(level.titleKey).tag(level)
                    }
                }
                Stepper(value: $model.trainingDaysPerWeek, in: 0...7) {
                    LabeledContent("onboarding.body.trainingDays") {
                        Text(model.trainingDaysPerWeek, format: .number)
                    }
                }
            }
        }
    }
}

private struct GoalStep: View {
    @Environment(AppModel.self) private var app
    @Bindable var model: OnboardingModel

    var body: some View {
        Form {
            Section {
                Picker("onboarding.goal.type", selection: $model.goalType) {
                    Text("goal.lose").tag(GoalType.lose)
                    Text("goal.maintain").tag(GoalType.maintain)
                    Text("goal.gain").tag(GoalType.gain)
                }
                .pickerStyle(.segmented)
                .onChange(of: model.goalType) { model.goalChanged() }

                if model.goalType != .maintain {
                    Stepper(value: $model.targetWeightKg, in: OnboardingModel.weightRange, step: 0.5) {
                        LabeledContent("onboarding.goal.target") {
                            Text(verbatim: Format.kg(model.targetWeightKg))
                        }
                    }
                    Picker("onboarding.goal.pace", selection: $model.weeklyKg) {
                        ForEach(OnboardingModel.paceOptions, id: \.self) { kg in
                            Text("onboarding.goal.pace.perWeek \(Format.kg(kg))").tag(kg)
                        }
                    }
                }
                Stepper(value: $model.stepGoal, in: 2000...30000, step: 500) {
                    LabeledContent("onboarding.goal.steps") {
                        Text(model.stepGoal, format: .number)
                    }
                }
            }

            Section {
                PlanPreviewView(state: model.preview) {
                    await model.refreshPreview(api: app.api)
                }
            } header: {
                Text("onboarding.plan.title")
            } footer: {
                Text("onboarding.plan.footer")
            }
        }
        // Le plan suit chaque réglage ; on attend que la personne s'arrête un instant.
        .task(id: model.draft) {
            try? await Task.sleep(for: .milliseconds(400))
            guard !Task.isCancelled else { return }
            await model.refreshPreview(api: app.api)
        }
    }
}

private struct PlanPreviewView: View {
    let state: OnboardingModel.PreviewState
    let retry: () async -> Void

    var body: some View {
        switch state {
        case .idle, .loading:
            HStack {
                ProgressView()
                Text("onboarding.plan.computing").foregroundStyle(.secondary)
            }
            .accessibilityElement(children: .combine)
        case .failed(let message):
            VStack(alignment: .leading, spacing: 8) {
                Text(verbatim: message)
                Button("action.retry") { Task { await retry() } }
                    .frame(minHeight: 44)
            }
        case .loaded(let preview):
            if let kcal = preview.plan?.settingsPatch?.kcalInGoal ?? preview.plan?.kcalInGoal {
                LabeledContent("plan.kcal") { Text(verbatim: Format.whole(kcal)) }
            }
            if let targets = preview.plan?.settingsPatch {
                if let protein = targets.proteinGoal { LabeledContent("plan.protein") { Text(verbatim: Format.grams(protein)) } }
                if let carbs = targets.carbsGoal { LabeledContent("plan.carbs") { Text(verbatim: Format.grams(carbs)) } }
                if let fat = targets.fatGoal { LabeledContent("plan.fat") { Text(verbatim: Format.grams(fat)) } }
            }
            if let eta = preview.pace?.etaDate.flatMap(DayKey.init), let date = Calendar.current.date(from: DateComponents(year: eta.year, month: eta.month, day: eta.day)) {
                LabeledContent("plan.eta") { Text(date, format: .dateTime.day().month(.wide).year()) }
            }
            ForEach(Array(preview.issueMessages().enumerated()), id: \.offset) { item in
                Label {
                    Text(verbatim: item.element.message)
                } icon: {
                    Image(systemName: "exclamationmark.circle").foregroundStyle(Color("Coral"))
                }
            }
        }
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
