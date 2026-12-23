import SwiftUI
import FadioFeatures

/// Objectif et plan : chaque réglage est recalculé par le serveur (aperçu en ligne), puis enregistré d'un coup.
struct GoalPlanView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.fadioContext) private var context
    @State private var model: GoalPlanEditorModel?

    var body: some View {
        Group {
            if let model {
                GoalPlanForm(model: model)
            } else {
                LoadingStateView()
            }
        }
        .settingsFormStyle()
        .navigationTitle(Text("settings.goalPlan.title"))
        .navigationBarTitleDisplayMode(.inline)
        .task {
            guard model == nil else { return }
            let editor = GoalPlanEditorModel(profile: app.profile, today: context.today)
            model = editor
            await editor.load(using: context.reader)
        }
    }
}

private struct GoalPlanForm: View {
    @Environment(AppModel.self) private var app
    @Environment(\.fadioContext) private var context
    @Bindable var model: GoalPlanEditorModel
    @Environment(NutritionMemory.self) private var nutrition: NutritionMemory?
    @State private var savedMessage = false

    private var timeZone: TimeZone { context.timeZone() }

    var body: some View {
        Form {
            goalSection
            Section {
                Stepper(value: $model.form.stepGoal, in: GoalPlanEditorModel.stepRange, step: 500) {
                    LabeledContent("onboarding.goal.steps") { Text(model.form.stepGoal, format: .number) }
                }
                issue(.stepGoal)
            }
            .listRowBackground(Color.fadioSurface)
            caloriesSection
            if let nutrition { perMealSection(nutrition) }
            previewSection
            refreshSection
            Section {
                NavigationLink { GoalHistoryView() } label: {
                    Label("settings.goalPlan.history", systemImage: "clock.arrow.circlepath")
                }
                NavigationLink { ProfileEditView() } label: {
                    Label("settings.goalPlan.body", systemImage: "figure.stand")
                }
            } footer: {
                Text("settings.goalPlan.body.footer")
            }
            .listRowBackground(Color.fadioSurface)
        }
        .safeAreaInset(edge: .bottom) {
            // Rien à enregistrer tant que rien n'a changé.
            if showsSaveBar {
                saveBar.transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(.snappy, value: showsSaveBar)
        .task(id: savedMessage) {
            guard savedMessage else { return }
            try? await Task.sleep(for: .seconds(3))
            if !Task.isCancelled { savedMessage = false }
        }
        .task(id: model.draft) {
            // Le plan suit chaque réglage ; on attend que la personne s'arrête un instant.
            try? await Task.sleep(for: .milliseconds(400))
            guard !Task.isCancelled else { return }
            await model.refreshPreview(using: context.reader)
        }
        .onChange(of: app.isOnline) { _, online in
            if online { Task { await model.refreshPreview(using: context.reader) } }
        }
    }

    // MARK: Cap

    private var goalSection: some View {
        Section {
            Picker("onboarding.goal.type", selection: $model.form.goalType) {
                ForEach(GoalType.allCases, id: \.self) { goal in
                    Text(goal.settingsTitleKey).tag(goal)
                }
            }
            .pickerStyle(.segmented)
            .onChange(of: model.form.goalType) { model.goalTypeChanged() }

            if model.form.goalType != .maintain {
                Stepper(value: $model.form.targetWeightKg, in: GoalPlanEditorModel.weightRange, step: 0.5) {
                    LabeledContent("onboarding.goal.target") { Text(verbatim: Format.kg(model.form.targetWeightKg)) }
                }
                .accessibilityValue(Text(verbatim: Format.kg(model.form.targetWeightKg)))
                issue(.targetWeightKg)

                Picker("settings.goalPlan.paceMode", selection: $model.form.paceMode) {
                    Text("settings.goalPlan.paceMode.weekly").tag(GoalPlanEditorModel.PaceMode.weekly)
                    Text("settings.goalPlan.paceMode.date").tag(GoalPlanEditorModel.PaceMode.date)
                }
                switch model.form.paceMode {
                case .weekly:
                    Picker("onboarding.goal.pace", selection: $model.form.weeklyKg) {
                        ForEach(GoalPlanEditorModel.paceOptions(including: model.form.weeklyKg), id: \.self) { kg in
                            Text("settings.goalPlan.perWeek \(Format.kg(kg))").tag(kg)
                        }
                    }
                    issue(.weeklyKg)
                case .date:
                    DatePicker("settings.goalPlan.targetDate", selection: targetDateBinding,
                               in: dateRange, displayedComponents: .date)
                    issue(.targetDate)
                }
            }
        } header: {
            Text("settings.goalPlan.goal")
        }
        .listRowBackground(Color.fadioSurface)
    }

    private var targetDateBinding: Binding<Date> {
        Binding(
            get: { (model.form.targetDate ?? context.today.adding(days: 90)).settingsDate(in: timeZone) },
            set: { model.form.targetDate = DayKey(date: $0, timeZone: timeZone) }
        )
    }

    private var dateRange: ClosedRange<Date> {
        context.today.adding(days: 7).settingsDate(in: timeZone)...context.today.adding(days: 3 * 365).settingsDate(in: timeZone)
    }

    // MARK: Protéines par repas

    /// Un repère gardé sur l'iPhone (il ne change pas le plan du serveur) : appliqué tout de suite.
    private func perMealSection(_ nutrition: NutritionMemory) -> some View {
        Section {
            Toggle(isOn: Binding(get: { nutrition.perMealProteinGoal },
                                 set: { nutrition.setPerMealProteinGoal($0); Haptics.selection() })) {
                Text("nutrition.split.perMeal")
            }
            .tint(.fadioViolet)
        } footer: {
            Text("nutrition.split.perMeal.detail \(Format.whole(MealProteinGoal.defaultTarget))")
        }
        .listRowBackground(Color.fadioSurface)
    }

    // MARK: Calories

    private var caloriesSection: some View {
        Section {
            Picker("settings.goalPlan.calorieMode", selection: $model.form.calorieMode) {
                Text("settings.goalPlan.calorieMode.auto").tag(CalorieMode.auto)
                Text("settings.goalPlan.calorieMode.manual").tag(CalorieMode.manual)
            }
            if model.form.calorieMode == .manual {
                Stepper(value: $model.form.manualKcalIn, in: GoalPlanEditorModel.kcalRange, step: 50) {
                    LabeledContent("settings.goalPlan.manualKcal") {
                        Text("settings.kcal \(Format.whole(model.form.manualKcalIn))")
                    }
                }
                issue(.manualKcalIn)
            }
        } footer: {
            Text(model.form.calorieMode == .auto ? LocalizedStringKey("settings.goalPlan.calorieMode.auto.footer") : "settings.goalPlan.calorieMode.manual.footer")
        }
        .listRowBackground(Color.fadioSurface)
    }

    // MARK: Aperçu

    private var previewSection: some View {
        Section {
            switch model.preview {
            case .idle:
                if !model.issues.isEmpty {
                    Text("settings.goalPlan.fixFirst").foregroundStyle(.secondary)
                } else {
                    HStack {
                        ProgressView()
                        Text("onboarding.plan.computing").foregroundStyle(.secondary)
                    }
                    .accessibilityElement(children: .combine)
                }
            case .loading:
                HStack {
                    ProgressView()
                    Text("onboarding.plan.computing").foregroundStyle(.secondary)
                }
                .accessibilityElement(children: .combine)
            case .offline:
                Label("settings.goalPlan.offline", systemImage: "wifi.slash")
                    .foregroundStyle(.secondary)
            case .failed(let error):
                VStack(alignment: .leading, spacing: 8) {
                    Text(verbatim: error.userMessage)
                    Button("action.retry") { Task { await model.refreshPreview(using: context.reader) } }
                        .frame(minHeight: 44)
                }
            case .loaded(let preview):
                PlanFigures(preview: preview, context: context)
            }
        } header: {
            Text("onboarding.plan.title")
        } footer: {
            Text("onboarding.plan.footer")
        }
        .listRowBackground(Color.fadioSurface)
    }

    // MARK: Rafraîchir

    @ViewBuilder
    private var refreshSection: some View {
        Section {
            switch model.refresh {
            case .idle:
                Button("settings.goalPlan.refresh") { Task { await model.checkRefresh(using: context.reader) } }
                    .frame(minHeight: 44)
                    .disabled(!app.isOnline)
            case .checking, .applying:
                ProgressView()
            case .proposal(let result):
                if result.isUpToDate {
                    Label("settings.goalPlan.refresh.upToDate", systemImage: "checkmark.circle")
                        .foregroundStyle(Color.fadioSuccessText)
                } else {
                    RefreshChanges(result: result)
                    Button("settings.goalPlan.refresh.apply") {
                        Task {
                            await model.applyRefresh(using: context.reader)
                            await app.reloadProfile()
                            await app.flush()
                        }
                    }
                    .frame(minHeight: 44)
                    Button("action.cancel", role: .cancel) { model.dismissRefresh() }
                        .frame(minHeight: 44)
                }
            case .applied:
                Label("settings.goalPlan.refresh.applied", systemImage: "checkmark.circle")
                    .foregroundStyle(Color.fadioSuccessText)
            case .failed(let error):
                Text(verbatim: error.userMessage).foregroundStyle(Color.fadioCoralText)
                Button("action.retry") { Task { await model.checkRefresh(using: context.reader) } }
                    .frame(minHeight: 44)
            }
        } footer: {
            Text("settings.goalPlan.refresh.footer")
        }
        .listRowBackground(Color.fadioSurface)
    }

    // MARK: Enregistrer

    private var showsSaveBar: Bool {
        model.hasChanges || model.isSaving || savedMessage || model.saveErrors.error != nil
    }

    private var saveBar: some View {
        VStack(spacing: 8) {
            if let error = model.saveErrors.error {
                Text(verbatim: error.userMessage)
                    .font(.footnote)
                    .foregroundStyle(Color.fadioCoralText)
            } else if savedMessage && !model.hasChanges {
                Label("settings.goalPlan.saved", systemImage: "checkmark.circle.fill")
                    .font(.footnote)
                    .foregroundStyle(Color.fadioSuccessText)
            }
            if model.hasChanges || model.isSaving {
                Button {
                    Task {
                        if await model.save(using: context.reader) {
                            savedMessage = true
                            await app.reloadProfile()
                            await app.flush()
                        }
                    }
                } label: {
                    Group {
                        if model.isSaving {
                            ProgressView().tint(.white)
                        } else {
                            Text("settings.goalPlan.save")
                        }
                    }
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(.fadioPrimary)
                .disabled(!model.canSave)
                .accessibilityIdentifier("settings.goalPlan.saveButton")
            }
        }
        .padding()
        .background(.bar)
    }

    @ViewBuilder
    private func issue(_ field: GoalPlanEditorModel.Field) -> some View {
        if let issue = model.issues[field] {
            SettingsFieldMessage(issue: issue.settingsMessageKey, serverRefused: false)
        } else if model.saveErrors.has(field.rawValue) {
            SettingsFieldMessage(issue: nil, serverRefused: true)
        }
    }
}

/// Les chiffres du plan, tels que le serveur les donne.
private struct PlanFigures: View {
    let preview: GoalPlanPreview
    let context: FadioContext

    var body: some View {
        if let kcal = preview.plan?.settingsPatch?.kcalInGoal ?? preview.plan?.kcalInGoal {
            LabeledContent("plan.kcal") { Text("settings.kcal \(Format.whole(kcal))") }
        }
        if let targets = preview.plan?.settingsPatch {
            if let protein = targets.proteinGoal { LabeledContent("plan.protein") { Text(verbatim: Format.grams(protein)) } }
            if let carbs = targets.carbsGoal { LabeledContent("plan.carbs") { Text(verbatim: Format.grams(carbs)) } }
            if let fat = targets.fatGoal { LabeledContent("plan.fat") { Text(verbatim: Format.grams(fat)) } }
        }
        if let tdee = preview.plan?.tdee {
            LabeledContent("settings.goalPlan.tdee") { Text("settings.kcal \(Format.whole(tdee))") }
        }
        if let weekly = preview.pace?.weeklyKg {
            LabeledContent("onboarding.goal.pace") { Text("settings.goalPlan.perWeek \(Format.kg(abs(weekly)))") }
        }
        if let eta = preview.pace?.etaDay {
            LabeledContent("plan.eta") {
                context.dayText(eta.settingsDate(in: context.timeZone()), .dateTime.day().month(.wide).year())
            }
        }
        ForEach(Array(preview.issueMessages().enumerated()), id: \.offset) { item in
            Label {
                Text(verbatim: item.element.message)
            } icon: {
                Image(systemName: "exclamationmark.circle").foregroundStyle(Color.fadioCoralText)
            }
        }
        if !preview.canSave && preview.issueMessages().isEmpty {
            Text("settings.goalPlan.cannotSave").foregroundStyle(.secondary)
        }
    }
}

/// Ce qu'un rafraîchissement du plan changerait.
private struct RefreshChanges: View {
    let result: GoalPlanRefreshResult

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("settings.goalPlan.refresh.proposal").font(.headline)
            if let kcal = result.patch?.kcalInGoal {
                LabeledContent("plan.kcal") { Text("settings.kcal \(Format.whole(kcal))") }
            }
            if let protein = result.patch?.proteinGoal { LabeledContent("plan.protein") { Text(verbatim: Format.grams(protein)) } }
            if let carbs = result.patch?.carbsGoal { LabeledContent("plan.carbs") { Text(verbatim: Format.grams(carbs)) } }
            if let fat = result.patch?.fatGoal { LabeledContent("plan.fat") { Text(verbatim: Format.grams(fat)) } }
            if let steps = result.patch?.stepGoal {
                LabeledContent("onboarding.goal.steps") { Text(Int(steps.rounded()), format: .number) }
            }
        }
        .accessibilityElement(children: .combine)
    }
}

/// L'historique des objectifs, du plus récent au plus ancien.
struct GoalHistoryView: View {
    @Environment(\.fadioContext) private var context
    @State private var history: Loadable<GoalHistory> = .idle

    var body: some View {
        Group {
            if let value = history.value {
                if value.history.isEmpty {
                    ContentUnavailableView("settings.goalPlan.history.empty", systemImage: "clock")
                } else {
                    List {
                        if history.isStale {
                            Label("sync.offline", systemImage: "wifi.slash").foregroundStyle(.secondary)
                                .listRowBackground(Color.fadioSurface)
                        }
                        ForEach(Array(value.history.reversed().enumerated()), id: \.offset) { item in
                            GoalHistoryRow(entry: item.element, timeZone: context.timeZone())
                                .listRowBackground(Color.fadioSurface)
                        }
                    }
                }
            } else if let error = history.error {
                ErrorStateView(message: error.userMessage) { await load() }
            } else {
                LoadingStateView()
            }
        }
        .settingsFormStyle()
        .navigationTitle(Text("settings.goalPlan.history"))
        .task { await load() }
        .refreshable { await load() }
    }

    private func load() async {
        history.startLoading()
        history = await context.reader.load(Endpoints.goalHistory(), previous: history)
    }
}

private struct GoalHistoryRow: View {
    let entry: GoalHistoryEntry
    let timeZone: TimeZone

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            if let day = entry.effectiveDay {
                Text("settings.goalPlan.history.since \(day.settingsDate(in: timeZone).formatted(.dateTime.day().month(.wide).year()))")
                    .font(.headline)
            }
            HStack(spacing: 16) {
                if let kcal = entry.goals.kcalInGoal { Text("settings.kcal \(Format.whole(kcal))") }
                if let steps = entry.goals.stepGoal { Text("settings.goalPlan.history.steps \(Int(steps.rounded()))") }
            }
            .font(.subheadline)
            .foregroundStyle(.secondary)
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .combine)
    }
}
