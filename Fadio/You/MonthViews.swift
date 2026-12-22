import SwiftUI
import FadioFeatures

// « Mon mois » et « Connexions et données » du profil (refonte) : objectifs du mois, coach de la
// semaine, journal (tableau ou calendrier), connexions.

// MARK: Objectifs du mois

struct YouMonthGoalsView: View {
    @Environment(\.fadioContext) private var context

    var body: some View {
        MonthGoalsContent(model: MonthGoalsModel(context: context), context: context)
    }
}

private struct MonthGoalsContent: View {
    @State private var model: MonthGoalsModel
    let context: FadioContext
    @State private var adding = false
    @State private var removing: MonthGoal?
    @Environment(AppModel.self) private var app

    init(model: MonthGoalsModel, context: FadioContext) {
        _model = State(wrappedValue: model)
        self.context = context
    }

    var body: some View {
        Group {
            switch model.document {
            case .idle, .loading(.none):
                LoadingStateView()
            case .failed(let error, .none):
                ErrorStateView(message: error.userMessage) { await model.load() }
            default:
                content
            }
        }
        .background(Color.fadioBackground.ignoresSafeArea())
        .navigationTitle(Text(monthDate, format: monthStyle))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button {
                    adding = true
                } label: {
                    Label("you.month.add", systemImage: "plus")
                }
            }
        }
        .sheet(isPresented: $adding) {
            NavigationStack {
                MonthGoalForm(model: model)
            }
        }
        .confirmationDialog("you.month.delete.confirm", isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }),
                            titleVisibility: .visible) {
            Button("you.objectives.delete", role: .destructive) {
                if let goal = removing { Task { await model.remove(goal, label: YouSyncLabel.monthGoals) } }
            }
            Button("action.cancel", role: .cancel) {}
        }
        .task(id: app.syncGeneration) { await model.load() }
        .youWriteErrorAlert($model.writeError)
    }

    private var monthDate: Date { context.startOfDay(DayMath.firstDay(of: model.month)) }

    private var monthStyle: Date.FormatStyle {
        var style = Date.FormatStyle.dateTime.month(.wide).year()
        style.timeZone = context.timeZone()
        return style
    }

    private var content: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: FadioSpacing.l) {
                if model.document.isStale { YouStaleNote() }
                if let recap = model.recap { recapCard(recap) }
                FadioSectionHeader("you.month.goals") {
                    let summary = model.summary
                    if summary.total > 0 {
                        Text("you.month.goals.onTrack \(summary.onTrack) \(summary.total)")
                            .foregroundStyle(Color.fadioInk2)
                    }
                }
                let goals = model.goals
                if goals.isEmpty {
                    FadioCard {
                        HStack(spacing: FadioSpacing.s) {
                            MascotView(pose: .tip, size: 64)
                            Text("you.month.empty")
                                .font(.subheadline)
                                .foregroundStyle(Color.fadioInk2)
                        }
                    }
                } else {
                    ForEach(goals) { goal in
                        goalCard(goal)
                    }
                }
                Button {
                    adding = true
                } label: {
                    Label("you.month.add", systemImage: "plus")
                }
                .buttonStyle(.fadioPrimary)
                let carry = model.carryOverCandidates
                if !carry.isEmpty {
                    Button {
                        Task { await model.carryOver(label: YouSyncLabel.monthGoals) }
                    } label: {
                        Text("you.month.carryOver \(carry.count)")
                    }
                    .buttonStyle(.fadioSecondaryWide)
                    .disabled(model.isSaving)
                }
            }
            .padding(FadioSpacing.m)
        }
        .refreshable { await model.load() }
    }

    // MARK: Récap

    private func recapCard(_ recap: MonthRecap) -> some View {
        VStack(alignment: .leading, spacing: FadioSpacing.s) {
            FadioSectionHeader("you.month.recap")
            FadioCard {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 120), spacing: FadioSpacing.s)], alignment: .leading, spacing: FadioSpacing.s) {
                    kpi(Text(recap.sessions, format: .number), "you.month.kpi.sessions", symbol: "dumbbell", color: .fadioCoral)
                    kpi(Text("you.month.kpi.days.value \(recap.activeDays) \(recap.days)"), "you.month.kpi.activeDays", symbol: "calendar", color: .fadioCoral)
                    if let steps = recap.stepsAvg {
                        kpi(Text(steps, format: .number.precision(.fractionLength(0))), "you.month.kpi.steps", symbol: "figure.walk", color: .fadioSky)
                    }
                    if let kcal = recap.kcalInAvg {
                        kpi(Text(kcal, format: .number.precision(.fractionLength(0))), "you.month.kpi.kcal", symbol: "flame", color: .fadioViolet)
                    }
                    if let delta = recap.weightDelta {
                        kpi(Text(verbatim: YouWeightFormat.signed(delta)), "you.month.kpi.weight", symbol: "scalemass", color: .fadioViolet)
                    }
                    kpi(Text("you.days \(recap.longestStreak)"), "you.month.kpi.streak", symbol: "flame.fill", color: .fadioAmber)
                }
                Text("you.month.recap.footer")
                    .font(.caption)
                    .foregroundStyle(Color.fadioInk2)
            }
        }
    }

    private func kpi(_ value: Text, _ label: LocalizedStringKey, symbol: String, color: Color) -> some View {
        HStack(spacing: FadioSpacing.xs) {
            FadioIconBadge(systemName: symbol, color: color, size: 32)
            VStack(alignment: .leading, spacing: 0) {
                value
                    .font(.headline.weight(.heavy))
                    .monospacedDigit()
                    .foregroundStyle(Color.fadioInk)
                Text(label)
                    .font(.caption)
                    .foregroundStyle(Color.fadioInk2)
            }
        }
        .accessibilityElement(children: .combine)
    }

    // MARK: Un objectif

    private func goalCard(_ goal: MonthGoal) -> some View {
        let evaluation = model.evaluation(of: goal)
        let onTrack = model.isOnTrack(goal)
        return FadioCard {
            HStack(alignment: .firstTextBaseline) {
                Text(verbatim: goal.title.isEmpty ? "" : goal.title)
                    .font(.headline)
                    .foregroundStyle(Color.fadioInk)
                if goal.title.isEmpty, let metric = goal.metric.flatMap(MonthGoalMetric.init(rawValue:)) {
                    Text(YouMonthText.metric(metric))
                        .font(.headline)
                        .foregroundStyle(Color.fadioInk)
                }
                Spacer(minLength: FadioSpacing.xs)
                YouTag(text: YouMonthText.priority(goal.priorityValue), color: .fadioViolet, textColor: .fadioVioletText)
            }
            HStack(spacing: FadioSpacing.xxs) {
                Text(YouMonthText.kind(goal))
                if let value = evaluation.value, let target = evaluation.target {
                    Text(verbatim: "·")
                    Text("you.objectives.progress \(YouMonthText.number(value, metric: goal.metric)) \(YouMonthText.number(target, metric: goal.metric))")
                        .monospacedDigit()
                } else if let target = evaluation.target {
                    Text(verbatim: "·")
                    Text("you.objectives.target \(YouMonthText.number(target, metric: goal.metric))")
                }
                if onTrack {
                    Text(verbatim: "·")
                    Text(evaluation.status == .achieved ? LocalizedStringKey("you.objectives.done") : "you.month.onTrack")
                        .foregroundStyle(Color.fadioSuccessText)
                }
            }
            .font(.footnote.weight(.semibold))
            .foregroundStyle(Color.fadioInk2)
            FadioProgressBar(progress: evaluation.progress, color: evaluation.status == .achieved ? .fadioSuccess : .fadioViolet)
            HStack {
                if goal.kind == .check {
                    Menu {
                        Button("you.month.outcome.achieved") { set(goal, .achieved) }
                        Button("you.month.outcome.partial") { set(goal, .partial) }
                        Button("you.month.outcome.missed") { set(goal, .missed) }
                        if goal.outcomeValue != nil {
                            Button("you.month.outcome.clear") { set(goal, nil) }
                        }
                    } label: {
                        Text(YouMonthText.outcome(goal.outcomeValue))
                            .frame(minHeight: 44)
                    }
                    .accessibilityHint(Text("you.month.outcome.hint"))
                }
                Spacer()
                Button(role: .destructive) {
                    removing = goal
                } label: {
                    Image(systemName: "trash")
                        .frame(width: 44, height: 44)
                }
                .accessibilityLabel(Text("you.objectives.delete"))
            }
            .font(.subheadline.weight(.bold))
            .foregroundStyle(Color.fadioVioletText)
        }
        .accessibilityElement(children: .contain)
    }

    private func set(_ goal: MonthGoal, _ outcome: MonthGoal.Outcome?) {
        Task { await model.setOutcome(goal, outcome, label: YouSyncLabel.monthGoals) }
    }
}

enum YouMonthText {
    static func priority(_ priority: MonthGoal.Priority) -> LocalizedStringKey {
        switch priority {
        case .primary: return "you.month.priority.primary"
        case .secondary: return "you.month.priority.secondary"
        case .bonus: return "you.month.priority.bonus"
        }
    }

    static func kind(_ goal: MonthGoal) -> LocalizedStringKey {
        switch goal.kind {
        case .check: return "you.month.kind.check"
        case .number: return "you.month.kind.number"
        case .auto:
            if let value = goal.metric.flatMap(MonthGoalMetric.init(rawValue:)) { return Self.metric(value) }
            return "you.month.kind.auto"
        }
    }

    static func metric(_ metric: MonthGoalMetric) -> LocalizedStringKey {
        switch metric {
        case .sessions: return "you.month.metric.sessions"
        case .activeDays: return "you.month.metric.activeDays"
        case .durationHours: return "you.month.metric.durationHours"
        case .streak: return "you.month.metric.streak"
        case .stepsAvg: return "you.month.metric.stepsAvg"
        case .kcalInAvg: return "you.month.metric.kcalInAvg"
        case .weightEnd: return "you.month.metric.weightEnd"
        }
    }

    static func outcome(_ outcome: MonthGoal.Outcome?) -> LocalizedStringKey {
        switch outcome {
        case .achieved: return "you.month.outcome.achieved"
        case .partial: return "you.month.outcome.partial"
        case .missed: return "you.month.outcome.missed"
        case .none: return "you.month.outcome.none"
        }
    }

    static func number(_ value: Double, metric: String?) -> String {
        switch metric {
        case "weightEnd": return Format.kg(value)
        case "durationHours": return value.formatted(.number.precision(.fractionLength(0...1)))
        default: return Format.whole(value)
        }
    }
}

/// Nouvel objectif du mois : non chiffré (je dirai s'il est tenu) ou mesuré par l'app.
private struct MonthGoalForm: View {
    let model: MonthGoalsModel
    @Environment(\.dismiss) private var dismiss
    @State private var title = ""
    @State private var priority: MonthGoal.Priority = .secondary
    @State private var measured = false
    @State private var metric: MonthGoalMetric = .sessions
    @State private var target: Double = 12
    @State private var saving = false

    private var canSave: Bool {
        measured ? target >= 0 : !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        Form {
            Section {
                TextField("you.month.form.title", text: $title)
                Picker("you.month.form.priority", selection: $priority) {
                    ForEach(MonthGoal.Priority.allCases, id: \.self) { value in
                        Text(YouMonthText.priority(value)).tag(value)
                    }
                }
            }
            .listRowBackground(Color.fadioSurface)
            Section {
                Toggle("you.month.form.measured", isOn: $measured.animation(FadioMotion.snappy))
                if measured {
                    Picker("you.month.form.metric", selection: $metric) {
                        ForEach(MonthGoalMetric.allCases, id: \.self) { value in
                            Text(YouMonthText.metric(value)).tag(value)
                        }
                    }
                    LabeledContent("you.objectives.form.target") {
                        TextField("you.objectives.form.target", value: $target, format: .number)
                            .keyboardType(.decimalPad)
                            .multilineTextAlignment(.trailing)
                            .frame(minHeight: 44)
                    }
                }
            } footer: {
                Text(measured ? LocalizedStringKey("you.month.form.measured.footer") : "you.month.form.check.footer")
            }
            .listRowBackground(Color.fadioSurface)
        }
        .fadioGroupedBackground()
        .navigationTitle("you.month.add")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("action.cancel") { dismiss() }
            }
            ToolbarItem(placement: .confirmationAction) {
                Button("you.objectives.form.create") {
                    saving = true
                    Task {
                        let ok = await model.add(title: title, priority: priority, metric: measured ? metric : nil,
                                                 target: measured ? target : nil, label: YouSyncLabel.monthGoals)
                        saving = false
                        if ok { dismiss() }
                    }
                }
                .disabled(!canSave || saving)
            }
        }
    }
}

// MARK: Coach de la semaine

struct YouWeeklyCoachView: View {
    @Environment(\.fadioContext) private var context

    var body: some View {
        WeeklyCoachContent(model: WeeklyCoachModel(context: context), context: context)
    }
}

private struct WeeklyCoachContent: View {
    @State private var model: WeeklyCoachModel
    let context: FadioContext
    @Environment(AppModel.self) private var app
    @Environment(AppRouter.self) private var router

    init(model: WeeklyCoachModel, context: FadioContext) {
        _model = State(wrappedValue: model)
        self.context = context
    }

    var body: some View {
        YouLoadableContent(state: model.state, isEmpty: { $0.isEmpty }, retry: { await model.load() }) {
            ScrollView {
                VStack(spacing: FadioSpacing.l) {
                    YouEmptyView(title: "you.coach.empty.title", message: "you.coach.empty.message", symbol: "text.bubble")
                    askCard
                }
                .padding(FadioSpacing.m)
            }
        } content: { _, stale in
            ScrollView {
                VStack(alignment: .leading, spacing: FadioSpacing.l) {
                    if stale { YouStaleNote() }
                    if let latest = model.latest { latestCard(latest) }
                    askCard
                    if !model.older.isEmpty {
                        FadioSectionHeader("you.coach.older")
                        YouRowGroup {
                            ForEach(model.older) { insight in
                                Button {
                                    router.present(.today(.insight(periodStart: insight.periodStart.flatMap { DayKey(String($0.prefix(10))) })))
                                } label: {
                                    YouRow(title: "you.coach.week", subtitle: weekText(insight), symbol: "calendar", color: .fadioViolet)
                                }
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(FadioSpacing.m)
            }
            .refreshable { await model.load() }
        }
        .background(Color.fadioBackground.ignoresSafeArea())
        .navigationTitle("you.coach.title")
        .navigationBarTitleDisplayMode(.inline)
        .task(id: app.syncGeneration) { await model.load() }
    }

    private func weekText(_ insight: Insight) -> Text {
        guard let start = insight.periodStart.flatMap({ DayKey(String($0.prefix(10))) }) else { return Text("you.coach.week") }
        var style = Date.FormatStyle.dateTime.day().month(.wide)
        style.timeZone = context.timeZone()
        return Text("you.coach.weekOf \(context.startOfDay(start).formatted(style))")
    }

    private func latestCard(_ insight: Insight) -> some View {
        FadioCard {
            HStack(alignment: .top, spacing: FadioSpacing.s) {
                MascotView(pose: .insights, size: 72)
                VStack(alignment: .leading, spacing: FadioSpacing.xxs) {
                    weekText(insight)
                        .font(.footnote.weight(.bold))
                        .foregroundStyle(Color.fadioVioletText)
                    if let title = insight.title {
                        Text(verbatim: title)
                            .font(.headline)
                            .foregroundStyle(Color.fadioInk)
                    }
                }
            }
            if let text = insight.text, insight.hasNarrative {
                Text(verbatim: text)
                    .font(.body)
                    .foregroundStyle(Color.fadioInk)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                Text("you.coach.numbersOnly")
                    .font(.subheadline)
                    .foregroundStyle(Color.fadioInk2)
            }
            if !insight.highlights.isEmpty {
                VStack(alignment: .leading, spacing: FadioSpacing.xs) {
                    ForEach(Array(insight.highlights.enumerated()), id: \.offset) { item in
                        Label {
                            Text(verbatim: item.element)
                                .foregroundStyle(Color.fadioInk)
                        } icon: {
                            Image(systemName: "checkmark.circle.fill")
                                .foregroundStyle(Color.fadioSuccessText)
                        }
                        .font(.subheadline.weight(.semibold))
                    }
                }
            }
            Button {
                router.present(.today(.insight(periodStart: insight.periodStart.flatMap { DayKey(String($0.prefix(10))) })))
            } label: {
                Text("you.coach.full")
            }
            .buttonStyle(.fadioSecondaryWide)
        }
    }

    private var askCard: some View {
        FadioCard(style: .tinted(.fadioViolet)) {
            HStack(spacing: FadioSpacing.xs) {
                FadioIconBadge(systemName: "sparkles", color: .fadioViolet)
                Text("you.coach.ask.title")
                    .font(.headline)
                    .foregroundStyle(Color.fadioInk)
                Spacer()
                YouTag(text: "you.tag.soon")
            }
            Text("you.coach.ask.message")
                .font(.subheadline)
                .foregroundStyle(Color.fadioInk2)
        }
        .accessibilityElement(children: .combine)
    }
}

// MARK: Journal

struct YouJournalView: View {
    @Environment(\.fadioContext) private var context

    var body: some View {
        JournalContent(model: JournalModel(context: context), context: context)
    }
}

private struct JournalContent: View {
    @State private var model: JournalModel
    let context: FadioContext
    @State private var csvFile: URL?
    @Environment(AppModel.self) private var app
    @ScaledMetric private var columnWidth: CGFloat = 84
    @ScaledMetric private var dayCell: CGFloat = 40
    @Environment(AppRouter.self) private var router
    @Environment(TodayModel.self) private var today

    /// Ouvre Aujourd'hui sur ce jour.
    private func open(_ day: DayKey) {
        Haptics.selection()
        router.show(.today)
        Task { await today.show(day) }
    }

    init(model: JournalModel, context: FadioContext) {
        _model = State(wrappedValue: model)
        self.context = context
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: FadioSpacing.m) {
                Picker("you.journal.mode", selection: $model.mode) {
                    Text("you.journal.mode.table").tag(JournalModel.Mode.table)
                    Text("you.journal.mode.calendar").tag(JournalModel.Mode.calendar)
                }
                .pickerStyle(.segmented)
                switch model.rows {
                case .idle, .loading(.none):
                    LoadingStateView().frame(minHeight: 240)
                case .failed(let error, .none):
                    ErrorStateView(message: error.userMessage) { await model.load() }
                default:
                    if model.rows.isStale { YouStaleNote() }
                    if model.mode == .table { table } else { calendar }
                }
            }
            .padding(FadioSpacing.m)
        }
        .background(Color.fadioBackground.ignoresSafeArea())
        .navigationTitle("you.journal.title")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                if let csvFile {
                    ShareLink(item: csvFile) {
                        Label("you.journal.share", systemImage: "square.and.arrow.up")
                    }
                } else {
                    Button {
                        csvFile = writeCSV()
                    } label: {
                        Label("you.journal.export", systemImage: "tablecells")
                    }
                    .disabled((model.rows.value ?? []).isEmpty)
                }
            }
        }
        .task(id: app.syncGeneration) { await model.load() }
        .onChange(of: model.columns) { csvFile = nil }
        .onDisappear {
            if let csvFile { try? FileManager.default.removeItem(at: csvFile) }
        }
    }

    private func writeCSV() -> URL? {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("fadio-journal", isDirectory: true)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let url = directory.appendingPathComponent("fadio-journal-\(context.today.rawValue).csv")
        do {
            try Data(model.csv.utf8).write(to: url, options: .atomic)
            return url
        } catch {
            return nil
        }
    }

    // MARK: Tableau

    private var table: some View {
        VStack(alignment: .leading, spacing: FadioSpacing.s) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: FadioSpacing.xs) {
                    ForEach(JournalColumn.allCases, id: \.self) { column in
                        let shown = model.isShown(column)
                        Button {
                            model.toggle(column)
                        } label: {
                            Text(YouJournalText.column(column))
                                .font(.subheadline.weight(.bold))
                                .foregroundStyle(shown ? Color.white : Color.fadioInk)
                                .padding(.horizontal, FadioSpacing.s)
                                .frame(minHeight: 44)
                                .background(shown ? Color.fadioViolet : Color.fadioSurface, in: Capsule())
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(shown ? .isSelected : [])
                    }
                }
            }
            let rows = model.rows.value ?? []
            if rows.isEmpty {
                YouEmptyView(title: "you.journal.empty.title", message: "you.journal.empty.message", symbol: "calendar")
            } else {
                FadioCard(padding: FadioSpacing.s) {
                    ScrollView(.horizontal) {
                        Grid(alignment: .leading, horizontalSpacing: FadioSpacing.s, verticalSpacing: FadioSpacing.xs) {
                            GridRow {
                                Text("you.journal.date")
                                    .frame(width: columnWidth, alignment: .leading)
                                ForEach(model.columns, id: \.self) { column in
                                    Text(YouJournalText.column(column))
                                        .frame(width: columnWidth, alignment: .leading)
                                }
                            }
                            .font(.caption.weight(.heavy))
                            .foregroundStyle(Color.fadioInk2)
                            .accessibilityHidden(true)
                            ForEach(rows) { row in
                                Divider().overlay(Color.fadioLine)
                                GridRow {
                                    Button {
                                        open(row.day)
                                    } label: {
                                        Text(context.startOfDay(row.day), format: dayStyle)
                                            .font(.subheadline.weight(.bold))
                                            .foregroundStyle(Color.fadioVioletText)
                                            .frame(width: columnWidth, alignment: .leading)
                                            .frame(minHeight: 44)
                                            .contentShape(Rectangle())
                                    }
                                    .buttonStyle(.plain)
                                    ForEach(model.columns, id: \.self) { column in
                                        cell(row, column)
                                            .frame(width: columnWidth, alignment: .leading)
                                    }
                                }
                                .font(.subheadline)
                                .monospacedDigit()
                                .foregroundStyle(Color.fadioInk)
                                .accessibilityElement(children: .combine)
                                .accessibilityHint(Text("you.journal.openDay"))
                            }
                        }
                    }
                }
                Button {
                    Task { await model.loadMore() }
                } label: {
                    if model.isLoadingMore {
                        ProgressView()
                    } else {
                        Text("you.journal.more")
                    }
                }
                .buttonStyle(.fadioSecondaryWide)
                .disabled(model.isLoadingMore)
            }
        }
    }

    private var dayStyle: Date.FormatStyle {
        var style = Date.FormatStyle.dateTime.weekday(.abbreviated).day()
        style.timeZone = context.timeZone()
        return style
    }

    @ViewBuilder
    private func cell(_ row: JournalRow, _ column: JournalColumn) -> some View {
        switch column {
        case .kcal: value(row.kcalIn.map(Format.whole))
        case .steps: value(row.steps.map(Format.whole))
        case .weight: value(row.weight.map(Format.kg))
        case .workout:
            if row.hasWorkout {
                Text(verbatim: row.workouts.map { $0.isEmpty ? "✓" : $0 }.joined(separator: " + "))
                    .lineLimit(2)
            } else if row.isRest {
                Text("you.journal.rest").foregroundStyle(Color.fadioInk2)
            } else {
                value(nil)
            }
        case .sleep: value(row.sleepHours.map { $0.formatted(.number.precision(.fractionLength(0...1))) + " h" })
        case .water: value(row.water.map(Format.liters))
        case .notes: value(row.notes).lineLimit(2)
        }
    }

    private func value(_ text: String?) -> Text {
        if let text { return Text(verbatim: text) }
        return Text(verbatim: "—").foregroundStyle(Color.fadioInk3)
    }

    // MARK: Calendrier

    private var calendar: some View {
        VStack(alignment: .leading, spacing: FadioSpacing.s) {
            HStack {
                Button {
                    Task { await model.showPreviousMonth() }
                } label: {
                    Image(systemName: "chevron.left").frame(width: 44, height: 44)
                }
                .accessibilityLabel(Text("you.journal.previousMonth"))
                Spacer()
                Text(context.startOfDay(DayMath.firstDay(of: model.calendarMonth)), format: monthStyle)
                    .font(.headline)
                    .foregroundStyle(Color.fadioInk)
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                Button {
                    model.showNextMonth()
                } label: {
                    Image(systemName: "chevron.right").frame(width: 44, height: 44)
                }
                .disabled(!model.canShowNextMonth)
                .accessibilityLabel(Text("you.journal.nextMonth"))
            }
            .foregroundStyle(Color.fadioVioletText)
            FadioCard(padding: FadioSpacing.s) {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 2), count: 7), spacing: FadioSpacing.xxs) {
                    ForEach(Array(weekdayLetters.enumerated()), id: \.offset) { item in
                        Text(verbatim: item.element)
                            .font(.caption.weight(.heavy))
                            .foregroundStyle(Color.fadioInk2)
                            .accessibilityHidden(true)
                    }
                    ForEach(Array(model.calendarDays.enumerated()), id: \.offset) { item in
                        if let day = item.element {
                            Button {
                                open(day.day)
                            } label: {
                                calendarCell(day)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .disabled(day.isFuture)
                            .accessibilityHint(Text("you.journal.openDay"))
                        } else {
                            Color.clear.frame(height: dayCell)
                        }
                    }
                }
            }
            HStack(spacing: FadioSpacing.m) {
                legend(color: .fadioCoral, text: "you.journal.legend.workout")
                legend(color: .fadioSuccess, text: "you.journal.legend.logged")
            }
        }
    }

    private var monthStyle: Date.FormatStyle {
        var style = Date.FormatStyle.dateTime.month(.wide).year()
        style.timeZone = context.timeZone()
        return style
    }

    /// Lundi en premier, comme le calendrier du profil.
    private var weekdayLetters: [String] {
        let symbols = context.calendar.veryShortStandaloneWeekdaySymbols
        guard symbols.count == 7 else { return symbols }
        return Array(symbols[1...]) + [symbols[0]]
    }

    private func calendarCell(_ day: JournalCalendarDay) -> some View {
        let date = context.startOfDay(day.day)
        return VStack(spacing: 2) {
            Text(verbatim: String(day.day.day))
                .font(.subheadline.weight(day.isToday ? .heavy : .semibold))
                .monospacedDigit()
                .foregroundStyle(day.isToday ? Color.white : (day.isFuture ? Color.fadioInk3 : Color.fadioInk))
            HStack(spacing: 2) {
                Circle().fill(day.hasWorkout ? Color.fadioCoral : Color.clear).frame(width: 5, height: 5)
                Circle().fill(day.isLogged && !day.hasWorkout ? Color.fadioSuccess : Color.clear).frame(width: 5, height: 5)
            }
        }
        .frame(maxWidth: .infinity, minHeight: dayCell)
        .background(day.isToday ? Color.fadioViolet : Color.clear, in: RoundedRectangle(cornerRadius: FadioRadius.control, style: .continuous))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(date, format: Date.FormatStyle.dateTime.day().month(.wide)))
        .accessibilityValue(calendarValue(day))
    }

    private func calendarValue(_ day: JournalCalendarDay) -> Text {
        if day.isFuture { return Text("you.streak.state.future") }
        if day.hasWorkout { return Text("you.streak.state.workout") }
        if day.isRest { return Text("you.streak.state.rest") }
        if day.isLogged { return Text("you.streak.state.logged") }
        return Text("you.streak.state.empty")
    }

    private func legend(color: Color, text: LocalizedStringKey) -> some View {
        HStack(spacing: FadioSpacing.xxs) {
            Circle().fill(color).frame(width: 8, height: 8).accessibilityHidden(true)
            Text(text)
        }
        .font(.caption.weight(.bold))
        .foregroundStyle(Color.fadioInk2)
    }
}

enum YouJournalText {
    static func column(_ column: JournalColumn) -> LocalizedStringKey {
        switch column {
        case .kcal: return "you.journal.column.kcal"
        case .steps: return "you.journal.column.steps"
        case .weight: return "you.journal.column.weight"
        case .workout: return "you.journal.column.workout"
        case .sleep: return "you.journal.column.sleep"
        case .water: return "you.journal.column.water"
        case .notes: return "you.journal.column.notes"
        }
    }
}

// MARK: Connexions et données

struct YouConnectionsView: View {
    @Environment(AppRouter.self) private var router
    @Environment(\.fadioContext) private var context
    @State private var integrations = IntegrationsModel()

    private var health: HealthSyncController { HealthSyncHub.controller }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: FadioSpacing.l) {
                // Chaque ligne ouvre sa propre partie (Santé, service tiers, ChatGPT), pas un écran commun.
                YouRowGroup {
                    Button {
                        router.present(.settings(.integrationsSection(.appleHealth)))
                    } label: {
                        YouRow(title: "settings.integrations.appleHealth", subtitle: Text("you.connections.health.subtitle"),
                               symbol: "heart.fill", color: .fadioCoral) {
                            status(health.isEnabled)
                        }
                    }
                    // Garmin et MyFitnessPal toujours listés : chacun ouvre sa propre partie des intégrations,
                    // qui dit « Bientôt disponible » tant que le serveur ne peut pas le relier.
                    ForEach(IntegrationsModel.linkableProviders, id: \.self) { provider in
                        Button {
                            if let section = IntegrationsSection(provider: provider) {
                                router.present(.settings(.integrationsSection(section)))
                            }
                        } label: {
                            YouRow(title: provider.settingsTitleKey, subtitle: Text(providerSubtitle(provider)),
                                   symbol: providerSymbol(provider), color: .fadioSky) {
                                providerStatus(provider)
                            }
                        }
                    }
                    Button {
                        router.present(.settings(.integrationsSection(.chatGPT)))
                    } label: {
                        YouRow(title: "settings.chatgpt.title", subtitle: Text("you.connections.chatgpt.subtitle"),
                               symbol: "sparkles", color: .fadioViolet) {
                            status(!(integrations.connections.value ?? []).isEmpty)
                        }
                    }
                    // La clé OpenAI (photos de repas, bilans rédigés) est autre chose que le connecteur ChatGPT.
                    Button {
                        router.present(.settings(.openAIKey))
                    } label: {
                        YouRow(title: "settings.openai.title", subtitle: Text("you.connections.openai.subtitle"),
                               symbol: "key.fill", color: .fadioViolet)
                    }
                }
                .buttonStyle(.plain)

                // Les brouillons ChatGPT (MCP) s'ouvrent depuis Aujourd'hui, où arrive leur notification.
                FadioCard(style: .tinted(.fadioSuccess)) {
                    HStack(spacing: FadioSpacing.xs) {
                        FadioIconBadge(systemName: "sparkles", color: .fadioSuccess)
                        Text("you.connections.drafts")
                            .font(.headline)
                            .foregroundStyle(Color.fadioInk)
                    }
                    Text("you.connections.drafts.message")
                        .font(.subheadline)
                        .foregroundStyle(Color.fadioInk2)
                }
                .accessibilityElement(children: .combine)

                FadioCard {
                    HStack(spacing: FadioSpacing.xs) {
                        FadioIconBadge(systemName: "person.badge.shield.checkmark", color: .fadioSky)
                        Text("you.connections.coachLink")
                            .font(.headline)
                            .foregroundStyle(Color.fadioInk)
                        Spacer()
                        YouTag(text: "you.tag.soon", color: .fadioSky, textColor: .fadioSkyText)
                    }
                    Text("you.connections.coachLink.message")
                        .font(.subheadline)
                        .foregroundStyle(Color.fadioInk2)
                }
                .accessibilityElement(children: .combine)

                FadioSectionHeader("you.connections.import")
                YouRowGroup {
                    Button {
                        router.present(.settings(.importsFrom(.myFitnessPal)))
                    } label: {
                        // L'import CSV reste possible sans connexion MyFitnessPal (rubrique « Importer », distincte de la ligne du haut).
                        YouRow(title: "settings.imports.myFitnessPal", subtitle: Text("settings.imports.myFitnessPal.subtitle"),
                               symbol: "doc.text", color: .fadioCoral)
                    }
                    Button {
                        router.present(.settings(.importsFrom(.hevy)))
                    } label: {
                        YouRow(title: "settings.imports.hevy", subtitle: Text("settings.imports.hevy.subtitle"),
                               symbol: "dumbbell", color: .fadioCoral)
                    }
                    Button {
                        router.present(.settings(.data))
                    } label: {
                        YouRow(title: "settings.imports.backup", subtitle: Text("settings.imports.backup.subtitle"),
                               symbol: "archivebox", color: .fadioViolet)
                    }
                }
                .buttonStyle(.plain)

                FadioSectionHeader("you.connections.data")
                YouRowGroup {
                    Button {
                        router.present(.settings(.data))
                    } label: {
                        YouRow(title: "you.connections.export", subtitle: Text("you.connections.export.subtitle"),
                               symbol: "square.and.arrow.up", color: .fadioSky)
                    }
                    NavigationLink(value: YouSheet.journal) {
                        YouRow(title: "you.journal.title", subtitle: Text("you.journal.subtitle"), symbol: "calendar", color: .fadioSky)
                    }
                    Button {
                        router.present(.today(.dataQuality))
                    } label: {
                        YouRow(title: "you.data.quality", subtitle: Text("you.data.quality.subtitle"),
                               symbol: "checkmark.shield", color: .fadioSuccess)
                    }
                }
                .buttonStyle(.plain)
            }
            .padding(FadioSpacing.m)
        }
        // La barre d'onglets et son accessoire flottent au-dessus du bas : la dernière ligne doit pouvoir remonter au-dessus.
        .contentMargins(.bottom, FadioSpacing.xxl * 3, for: .scrollContent)
        // Test UI : prouve que l'écran Connexions est bien affiché.
        .accessibilityIdentifier("you.connections.screen")
        .background(Color.fadioBackground.ignoresSafeArea())
        .navigationTitle("you.connections.title")
        .navigationBarTitleDisplayMode(.inline)
        .task {
            await integrations.load(using: context.reader)
        }
    }

    @ViewBuilder
    private func providerStatus(_ provider: IntegrationProvider) -> some View {
        switch integrations.availability(of: provider) {
        case .unknown:
            EmptyView()
        case .soon:
            YouTag(text: "settings.integrations.soon", color: .fadioSky, textColor: .fadioSkyText)
        case .connected:
            status(true)
        case .notConnected:
            status(false)
        }
    }

    private func providerSubtitle(_ provider: IntegrationProvider) -> LocalizedStringKey {
        switch provider {
        case .appleHealth: return "you.connections.health.subtitle"
        case .garmin: return "you.connections.garmin.subtitle"
        case .myFitnessPal: return "you.connections.myFitnessPal.subtitle"
        }
    }

    private func providerSymbol(_ provider: IntegrationProvider) -> String {
        switch provider {
        case .appleHealth: return "heart.fill"
        case .garmin: return "applewatch"
        case .myFitnessPal: return "fork.knife"
        }
    }

    private func status(_ connected: Bool) -> some View {
        YouTag(text: connected ? "settings.integrations.connected" : "settings.integrations.notConnected",
               color: connected ? .fadioSuccess : .fadioInk3,
               textColor: connected ? .fadioSuccessText : .fadioInk2)
    }
}
