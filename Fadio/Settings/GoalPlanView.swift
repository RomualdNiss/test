import SwiftUI
import FadioFeatures

/// Objectif et plan : le plan en haut, avec son calcul, puis les mêmes questions qu'à l'inscription. Chaque réponse
/// est recalculée par le serveur (aperçu en ligne) ; rien n'est enregistré avant « Enregistrer le plan ».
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
    @State private var paces = PaceOffersModel()

    var body: some View {
        Form {
            planSection
            goalSection
            activitySection
            bodySection
            caloriesSection
            if let nutrition { perMealSection(nutrition) }
            refreshSection
            Section {
                NavigationLink { GoalHistoryView() } label: {
                    Label("settings.goalPlan.history", systemImage: "clock.arrow.circlepath")
                }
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

    // MARK: Plan

    private var planSection: some View {
        Section {
            VStack(alignment: .leading, spacing: FadioSpacing.s) {
                if model.neverPlanned {
                    Label("settings.goalPlan.neverPlanned", systemImage: "info.circle")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(Color.fadioAmberText)
                }
                planContent
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .listRowInsets(EdgeInsets())
            .listRowBackground(Color.clear)
            .listRowSeparator(.hidden)
        }
    }

    @ViewBuilder
    private var planContent: some View {
        switch model.preview {
        case .idle:
            if model.issues.isEmpty {
                PlanComputing()
            } else {
                Text("settings.goalPlan.fixFirst").foregroundStyle(Color.fadioInk2)
            }
        case .loading:
            PlanComputing()
        case .offline:
            Label("settings.goalPlan.offline", systemImage: "wifi.slash").foregroundStyle(Color.fadioInk2)
        case .failed(let error):
            PlanFailure(error: error) { await model.refreshPreview(using: context.reader) }
        case .loaded(let preview):
            PlanSummary(preview: preview, goal: model.form.goalType, targetKg: model.form.targetWeightKg, today: model.today, foldsDetails: true)
            if !preview.canSave { PlanProblems(problems: preview.problems) }
        }
    }

    // MARK: Cap

    private var goalSection: some View {
        Section {
            QuestionRow(title: "onboarding.goal.type", answer: PlanText.goal(model.form.goalType), question: "onboarding.goal.title",
                        value: goalBinding) { GoalQuestion(goal: $0) }
            issue(.goalType)
            if model.form.goalType != .maintain {
                QuestionRow(title: "onboarding.goal.target", answer: Format.kg(model.form.targetWeightKg), question: "plan.target.title",
                            value: $model.form.targetWeightKg.asOptional, isValid: isValidTarget) {
                    TargetWheel(goal: model.form.goalType, currentKg: model.form.currentWeightKg, heightCm: model.form.heightCm, target: $0)
                }
                issue(.targetWeightKg)
                QuestionRow(title: "settings.goalPlan.paceMode", answer: paceAnswer, question: "plan.pace.title",
                            value: paceBinding, isValid: isValidPace) { choice in
                    PaceQuestion(choice: choice, model: model, paces: paces, reader: context.reader)
                }
                issue(.weeklyKg)
                issue(.targetDate)
            }
        } header: {
            Text("settings.goalPlan.goal")
        }
        .listRowBackground(Color.fadioSurface)
    }

    private var goalBinding: Binding<GoalType?> {
        Binding(
            get: { model.form.goalType },
            set: { goal in
                guard let goal, goal != model.form.goalType else { return }
                model.form.goalType = goal
                model.goalTypeChanged()
            }
        )
    }

    private func isValidTarget(_ target: Double?) -> Bool {
        guard let target else { return false }
        return PlanRules.targetProblem(goal: model.form.goalType, targetKg: target, currentKg: model.form.currentWeightKg,
                                       heightCm: model.form.heightCm) == nil
    }

    private func isValidPace(_ choice: PaceChoice) -> Bool {
        guard choice.isComplete else { return false }
        switch choice.mode {
        case .weekly: return (choice.weeklyKg ?? 0) <= model.maximumWeeklyKg
        case .date:
            guard let day = choice.targetDate, let earliest = model.earliestTargetDay else { return true }
            return day >= earliest
        }
    }

    private var paceAnswer: String? {
        switch model.form.paceMode {
        case .weekly: return String(localized: "settings.goalPlan.perWeek \(Format.weeklyKg(model.form.weeklyKg))")
        case .date: return model.form.targetDate.map { String(localized: "settings.goalPlan.forDay \(PlanText.day($0, today: model.today))") }
        }
    }

    private var paceBinding: Binding<PaceChoice> {
        Binding(
            get: { PaceChoice(mode: model.form.paceMode, weeklyKg: model.form.weeklyKg, targetDate: model.form.targetDate) },
            set: { choice in
                model.form.paceMode = choice.mode
                if let weekly = choice.weeklyKg { model.form.weeklyKg = weekly }
                if choice.mode == .date { model.form.targetDate = choice.targetDate }
            }
        )
    }

    // MARK: Activité et corps

    private var activitySection: some View {
        Section {
            ActivityQuestionRows(job: $model.form.activityLevel, sessions: $model.form.sessionsPerWeek)
            QuestionRow(title: "onboarding.goal.steps", answer: model.form.stepGoal.formatted(), question: "onboarding.steps.title",
                        subtitle: "onboarding.steps.subtitle", value: $model.form.stepGoal.asDouble, isValid: { $0 != nil }) {
                NumberWheel(spec: .steps, value: $0, start: WheelStart.steps)
            }
            issue(.stepGoal)
        } header: {
            Text("settings.goalPlan.activity")
        }
        .listRowBackground(Color.fadioSurface)
    }

    private var bodySection: some View {
        Section {
            BodyQuestionRows(sex: $model.form.sex, birthDate: $model.form.birthDate, heightCm: $model.form.heightCm,
                             weightKg: $model.form.currentWeightKg, weightFollowsJournal: model.weightFollowsJournal, today: model.today)
        } header: {
            Text("settings.goalPlan.body")
        }
        .listRowBackground(Color.fadioSurface)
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
                QuestionRow(title: "settings.goalPlan.manualKcal", answer: String(localized: "settings.kcal \(Format.whole(model.form.manualKcalIn))"),
                            question: "settings.goalPlan.manualKcal.title", value: $model.form.manualKcalIn.asOptional, isValid: isValidIntake) {
                    ManualCaloriesQuestion(minimum: model.minimumManualKcal, kcal: $0)
                }
                if model.isManualTooLow, let minimum = model.minimumManualKcal {
                    CaloriesGuard(minimum: minimum) { model.form.manualKcalIn = minimum }
                        .padding(.vertical, FadioSpacing.xs)
                }
                issue(.manualKcalIn)
            }
            Toggle(isOn: $model.form.suggestedMacros) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("settings.goalPlan.suggestedMacros")
                    Text("settings.goalPlan.suggestedMacros.detail")
                        .font(.footnote)
                        .foregroundStyle(Color.fadioInk2)
                }
            }
            .tint(.fadioViolet)
        } footer: {
            Text(model.form.calorieMode == .auto ? LocalizedStringKey("settings.goalPlan.calorieMode.auto.footer") : "settings.goalPlan.calorieMode.manual.footer")
        }
        .listRowBackground(Color.fadioSurface)
    }

    private func isValidIntake(_ kcal: Double?) -> Bool {
        guard let kcal else { return false }
        return kcal >= (model.minimumManualKcal ?? 0)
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

/// Le rythme choisi : tant par semaine, ou une date à tenir.
struct PaceChoice: Equatable {
    var mode: GoalPlanEditorModel.PaceMode
    var weeklyKg: Double?
    var targetDate: DayKey?

    var isComplete: Bool { mode == .weekly ? weeklyKg != nil : targetDate != nil }
}

/// Les cartes de rythme de l'inscription, avec en plus « Pour une date ».
private struct PaceQuestion: View {
    @Binding var choice: PaceChoice
    let model: GoalPlanEditorModel
    let paces: PaceOffersModel
    let reader: CachingReader
    @Environment(\.dismiss) private var dismiss

    private static let utc = TimeZone(identifier: "UTC") ?? .current

    var body: some View {
        VStack(alignment: .leading, spacing: FadioSpacing.s) {
            PaceCards(paces: paces, weeklyKg: weekly, targetKg: model.form.targetWeightKg, today: model.today, retry: load) {
                model.form.goalType = .maintain
                model.goalTypeChanged()
                dismiss()
            }
            ChoiceCard("settings.goalPlan.paceMode.date", detail: Text("settings.goalPlan.paceMode.date.detail"), isSelected: choice.mode == .date) {
                choice.mode = .date
                keepDatePossible()
            }
            if choice.mode == .date {
                FadioCard(padding: FadioSpacing.s) {
                    DatePicker("settings.goalPlan.targetDate", selection: day, in: range, displayedComponents: .date)
                        .datePickerStyle(.wheel)
                        .labelsHidden()
                        .environment(\.timeZone, Self.utc)
                        .frame(maxWidth: .infinity)
                }
                if let earliest = model.earliestTargetDay {
                    Text("plan.pace.earliest \(PlanText.day(earliest, today: model.today)) \(Format.weeklyKg(model.maximumWeeklyKg))")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(Color.fadioInk2)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .onAppear { if choice.mode == .date { keepDatePossible() } }
        .task { await load() }
    }

    /// La date proposée au départ, ou la plus proche possible quand celle choisie ne tient plus.
    private func keepDatePossible() {
        let day = choice.targetDate ?? model.today.adding(days: 90)
        choice.targetDate = max(day, firstDay)
    }

    private var firstDay: DayKey { max(model.today.adding(days: 7), model.earliestTargetDay ?? model.today) }

    /// Aucune carte n'est cochée quand on vise une date.
    private var weekly: Binding<Double?> {
        Binding(
            get: { choice.mode == .weekly ? choice.weeklyKg : nil },
            set: { choice.mode = .weekly; choice.weeklyKg = $0 }
        )
    }

    private var day: Binding<Date> {
        Binding(
            get: { (choice.targetDate ?? model.today.adding(days: 90)).settingsDate(in: Self.utc) },
            set: { choice.targetDate = DayKey(date: $0, timeZone: Self.utc) }
        )
    }

    private var range: ClosedRange<Date> {
        // Un gros écart peut demander plus de trois ans : la fin de la roulette suit.
        let last = max(model.today.adding(days: 3 * 365), firstDay.adding(days: 365))
        return firstDay.settingsDate(in: Self.utc)...last.settingsDate(in: Self.utc)
    }

    private func load() async {
        let options = GoalPlanEditorModel.paceOptions(including: model.form.weeklyKg)
        await paces.load(paces: options, draft: { model.draft(weekly: $0) }) { draft in
            try await reader.fetchLive(Endpoints.goalPlanPreview(draft))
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
                    FadioEmptyState(pose: .tip, title: "settings.goalPlan.history.empty")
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
