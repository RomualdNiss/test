import SwiftUI
import FadioFeatures

/// Le modèle d'Aujourd'hui pour une feuille : celui de la session, sinon un modèle neuf sur le même contexte.
private struct TodayModelResolver {
    let shared: TodayModel?
    let context: FadioContext

    @MainActor
    func resolve() -> TodayModel {
        shared ?? TodayModel(context: context, memory: TodayMemory(store: UserDefaultsTodayStore()))
    }
}

/// Barre d'outils commune : fermer.
private struct CloseToolbar: ToolbarContent {
    let dismiss: DismissAction

    var body: some ToolbarContent {
        ToolbarItem(placement: .cancellationAction) {
            Button("action.done") { dismiss() }
        }
    }
}

// MARK: - Eau

struct WaterSheet: View {
    let day: DayKey
    @Environment(TodayModel.self) private var shared: TodayModel?
    @Environment(\.fadioContext) private var context
    @Environment(\.dismiss) private var dismiss
    @State private var custom = ""
    @State private var goalModel: HydrationGoalModel?
    @State private var goalDraft = ""
    @State private var added: Double = 0

    var body: some View {
        let today = TodayModelResolver(shared: shared, context: context).resolve()
        NavigationStack {
            Form {
                Section {
                    LabeledContent("today.water.today") {
                        Text(verbatim: Format.liters(today.day == day ? today.waterLiters : added))
                            .monospacedDigit()
                    }
                    if let goal = goalModel?.goal.value ?? nil {
                        LabeledContent("today.water.goal") { Text(verbatim: Format.liters(goal)) }
                    }
                }
                Section {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 88), spacing: 8)], spacing: 8) {
                        ForEach(WaterPresets.amounts, id: \.self) { liters in
                            Button {
                                Task {
                                    if await today.logWater(liters: liters, on: day) { added += liters }
                                }
                            } label: {
                                Text(verbatim: "+\(Format.liters(liters))")
                                    .font(.body.weight(.semibold))
                                    .frame(maxWidth: .infinity, minHeight: 44)
                            }
                            .buttonStyle(.bordered)
                            .accessibilityLabel(Text("today.water.add \(Format.liters(liters))"))
                        }
                    }
                    .padding(.vertical, 4)
                } header: {
                    Text("today.water.quick")
                }
                Section {
                    HStack {
                        TextField("today.water.custom.placeholder", text: $custom)
                            .keyboardType(.numberPad)
                        Text("today.water.custom.unit").foregroundStyle(.secondary)
                        Button("today.water.custom.add") {
                            guard let liters = WaterPresets.liters(fromMilliliters: custom) else { return }
                            custom = ""
                            Task { if await today.logWater(liters: liters, on: day) { added += liters } }
                        }
                        .disabled(WaterPresets.liters(fromMilliliters: custom) == nil)
                    }
                    .frame(minHeight: 44)
                } header: {
                    Text("today.water.custom")
                }
                Section {
                    HStack {
                        TextField("today.water.goal.placeholder", text: $goalDraft)
                            .keyboardType(.decimalPad)
                        Text("today.water.goal.unit").foregroundStyle(.secondary)
                        Button("today.water.goal.save") {
                            let cleaned = goalDraft.replacingOccurrences(of: ",", with: ".")
                            guard let liters = Double(cleaned), liters > 0, liters <= 10 else { return }
                            Task { await goalModel?.set(liters: liters) }
                        }
                    }
                    .frame(minHeight: 44)
                } header: {
                    Text("today.water.goal.edit")
                } footer: {
                    Text("today.water.footer")
                }
                if let error = today.writeError ?? goalModel?.writeError {
                    Section { Text(verbatim: error.userMessage).foregroundStyle(Color("Coral")) }
                }
            }
            .navigationTitle(Text("home.water.title"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { CloseToolbar(dismiss: dismiss) }
            .sensoryFeedback(.increase, trigger: added)
            .task {
                let model = HydrationGoalModel(context: context)
                goalModel = model
                await model.load()
                if let goal = model.goal.value ?? nil { goalDraft = goal.formatted(.number.precision(.fractionLength(0...2))) }
            }
        }
    }
}

// MARK: - Pesée

struct WeightSheet: View {
    let day: DayKey
    @Environment(TodayModel.self) private var shared: TodayModel?
    @Environment(\.fadioContext) private var context
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @FocusState private var focused: Bool

    var body: some View {
        let today = TodayModelResolver(shared: shared, context: context).resolve()
        NavigationStack {
            Form {
                Section {
                    HStack {
                        TextField("today.weight.placeholder", text: $text)
                            .keyboardType(.decimalPad)
                            .font(.largeTitle.weight(.bold).monospacedDigit())
                            .focused($focused)
                        Text("today.weight.unit")
                            .font(.title2)
                            .foregroundStyle(.secondary)
                    }
                    .frame(minHeight: 64)
                } footer: {
                    if let last = lastWeight {
                        Text(verbatim: String(localized: "today.weight.last \(Format.kg(last))"))
                    }
                }
                if !text.isEmpty, WeightInput.kilograms(from: text) == nil {
                    Section { Text("today.weight.invalid").foregroundStyle(Color("Coral")) }
                }
                if let error = today.writeError {
                    Section { Text(verbatim: error.userMessage).foregroundStyle(Color("Coral")) }
                }
            }
            .navigationTitle(Text(verbatim: TodayText.dayTitle(day, context: context)))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("action.cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("today.weight.save") {
                        guard let kg = WeightInput.kilograms(from: text) else { return }
                        Task {
                            if await today.logWeight(kg: kg, on: day) { dismiss() }
                        }
                    }
                    .disabled(WeightInput.kilograms(from: text) == nil)
                }
            }
            .onAppear {
                if let current = (today.day == day ? today.weightKg : nil) {
                    text = current.formatted(.number.precision(.fractionLength(0...2)).grouping(.never))
                }
                focused = true
            }
        }
    }

    private var lastWeight: Double? {
        app.profile?.currentWeightKg
    }
}

// MARK: - Récupération

struct RecoverySheet: View {
    let day: DayKey
    @Environment(TodayModel.self) private var shared: TodayModel?
    @Environment(\.fadioContext) private var context
    @Environment(\.dismiss) private var dismiss
    @State private var values = RecoveryValues()
    @State private var didPrefill = false

    var body: some View {
        let today = TodayModelResolver(shared: shared, context: context).resolve()
        NavigationStack {
            Form {
                Section {
                    OptionalStepper(title: "today.recovery.sleep", value: $values.sleepHours, range: 0...16, step: 0.5, defaultValue: 7.5) {
                        TodayText.hours($0)
                    }
                    ScalePicker(title: "today.recovery.sleepQuality", value: $values.sleepQuality)
                } header: {
                    Text("today.recovery.section.sleep")
                }
                Section {
                    ScalePicker(title: "today.recovery.soreness", value: $values.soreness)
                    ScalePicker(title: "today.recovery.mood", value: $values.mood)
                    Toggle("today.recovery.restDay", isOn: Binding(get: { values.restDay ?? false }, set: { values.restDay = $0 }))
                        .frame(minHeight: 44)
                } header: {
                    Text("today.recovery.section.body")
                }
                Section {
                    OptionalStepper(title: "today.recovery.restingHr", value: $values.restingHr, range: 30...120, step: 1, defaultValue: 60) {
                        String(localized: "today.recovery.bpm \(Format.whole($0))")
                    }
                    OptionalStepper(title: "today.recovery.hrv", value: $values.hrv, range: 5...200, step: 1, defaultValue: 50) {
                        String(localized: "today.recovery.ms \(Format.whole($0))")
                    }
                } header: {
                    Text("today.recovery.section.heart")
                } footer: {
                    Text("today.recovery.footer")
                }
                if let error = today.writeError {
                    Section { Text(verbatim: error.userMessage).foregroundStyle(Color("Coral")) }
                }
            }
            .navigationTitle(Text("today.recovery.title"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("action.cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("today.recovery.save") {
                        Task { if await today.logRecovery(values, on: day) { dismiss() } }
                    }
                    .disabled(values.isEmpty || !values.isValid)
                }
            }
            .onAppear {
                guard !didPrefill else { return }
                didPrefill = true
                if today.day == day { values = RecoveryValues(entry: today.entry) }
            }
        }
    }
}

/// Un nombre facultatif : « Ajouter », puis un pas à pas.
private struct OptionalStepper: View {
    let title: LocalizedStringKey
    @Binding var value: Double?
    let range: ClosedRange<Double>
    let step: Double
    let defaultValue: Double
    let format: (Double) -> String

    var body: some View {
        if let current = value {
            Stepper(value: Binding(get: { current }, set: { value = $0 }), in: range, step: step) {
                LabeledContent(title) { Text(verbatim: format(current)).monospacedDigit() }
            }
            .frame(minHeight: 44)
            .swipeActions {
                Button("today.recovery.clear", role: .destructive) { value = nil }
            }
        } else {
            Button {
                value = defaultValue
            } label: {
                LabeledContent(title) { Text("today.recovery.add").foregroundStyle(Color.accentColor) }
            }
            .frame(minHeight: 44)
        }
    }
}

/// Une échelle de 1 à 5.
private struct ScalePicker: View {
    let title: LocalizedStringKey
    @Binding var value: Double?

    var body: some View {
        Picker(title, selection: Binding(get: { value.map { Int($0) } ?? 0 }, set: { value = $0 == 0 ? nil : Double($0) })) {
            Text("today.recovery.scale.none").tag(0)
            ForEach(1...5, id: \.self) { level in
                Text(verbatim: "\(level)").tag(level)
            }
        }
        .frame(minHeight: 44)
    }
}

// MARK: - Brouillon ChatGPT

struct DraftSheet: View {
    let id: String
    @Environment(\.fadioContext) private var context
    @Environment(AppModel.self) private var app
    @Environment(TodayModel.self) private var shared: TodayModel?
    @Environment(\.dismiss) private var dismiss
    @State private var model: DraftModel?

    var body: some View {
        NavigationStack {
            Group {
                if let model {
                    DraftContent(model: model)
                } else {
                    LoadingStateView()
                }
            }
            .navigationTitle(Text("today.draft.title"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { CloseToolbar(dismiss: dismiss) }
            .task {
                let memory = shared?.memory ?? TodayMemory(store: UserDefaultsTodayStore())
                let created = DraftModel(id: id, context: context, memory: memory, userId: app.profile?.id)
                model = created
                await created.load()
            }
        }
    }
}

private struct DraftContent: View {
    let model: DraftModel

    private func outcomeSymbol(_ outcome: DraftModel.Outcome) -> String {
        outcome == .approved ? "checkmark.circle.fill" : "xmark.circle"
    }

    var body: some View {
        if model.draft.value == nil, let error = model.draft.error {
            ErrorStateView(message: error.kind == .notFound ? String(localized: "today.draft.gone") : error.userMessage) {
                await model.load()
            }
        } else if let preview = model.preview, let draft = model.draft.value {
            Form {
                Section {
                    Text(verbatim: preview.title ?? String(localized: "today.draft.untitled"))
                        .font(.headline)
                    LabeledContent("today.draft.kind") {
                        Text(draft.kindValue == .routine ? LocalizedStringKey("today.draft.kind.routine") : LocalizedStringKey("today.draft.kind.workout"))
                    }
                    if let expires = draft.expiresAt.flatMap(CelebrationDates.parse) {
                        LabeledContent("today.draft.expires") { Text(expires, style: .relative) }
                    }
                } footer: {
                    Text("today.draft.footer")
                }
                if !preview.lines.isEmpty {
                    Section("today.draft.content") {
                        ForEach(Array(preview.lines.enumerated()), id: \.offset) { _, line in
                            Text(verbatim: line)
                        }
                    }
                }
                Section {
                    if model.belongsToAnotherAccount {
                        Text("today.draft.otherAccount").foregroundStyle(Color("Coral"))
                    } else if let outcome = model.outcome {
                        Label(outcome == .approved ? LocalizedStringKey("today.draft.approved") : LocalizedStringKey("today.draft.declined"),
                              systemImage: outcomeSymbol(outcome))
                            .foregroundStyle(outcome == .approved ? Color("Success") : Color.secondary)
                    } else if model.canDecide {
                        Button {
                            Task { await model.decide(approve: true) }
                        } label: {
                            Text("today.draft.approve").frame(maxWidth: .infinity, minHeight: 44)
                        }
                        .buttonStyle(.borderedProminent)
                        .disabled(model.isSending)
                        Button(role: .destructive) {
                            Task { await model.decide(approve: false) }
                        } label: {
                            Text("today.draft.decline").frame(maxWidth: .infinity, minHeight: 44)
                        }
                        .disabled(model.isSending)
                    } else {
                        Text("today.draft.closed").foregroundStyle(.secondary)
                    }
                    if let error = model.error {
                        Text(verbatim: error.userMessage).foregroundStyle(Color("Coral"))
                    }
                }
            }
        } else {
            LoadingStateView()
        }
    }
}

// MARK: - Qualité des données

struct DataQualitySheet: View {
    @Environment(\.fadioContext) private var context
    @Environment(\.dismiss) private var dismiss
    @State private var model: DataQualityModel?

    var body: some View {
        NavigationStack {
            Group {
                if let model {
                    DataQualityContent(model: model)
                } else {
                    LoadingStateView()
                }
            }
            .navigationTitle(Text("today.quality.title"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { CloseToolbar(dismiss: dismiss) }
            .task {
                let created = DataQualityModel(context: context)
                model = created
                await created.load()
            }
        }
    }
}

private struct DataQualityContent: View {
    let model: DataQualityModel
    @Environment(\.fadioContext) private var context

    var body: some View {
        if model.issues.value == nil, let error = model.issues.error {
            ErrorStateView(message: error.userMessage) { await model.load() }
        } else if let issues = model.issues.value {
            List {
                if model.issues.isStale {
                    StaleNotice().listRowBackground(Color.clear)
                }
                if issues.isEmpty {
                    ContentUnavailableView("today.quality.empty", systemImage: "checkmark.shield",
                                           description: Text("today.quality.empty.detail"))
                }
                ForEach(issues) { issue in
                    VStack(alignment: .leading, spacing: 6) {
                        Text(verbatim: issue.title ?? String(localized: "today.quality.issue"))
                            .font(.headline)
                        if let message = issue.message {
                            Text(verbatim: message).font(.subheadline).foregroundStyle(.secondary)
                        }
                        if let date = issue.date.flatMap({ DayKey(String($0.prefix(10))) }) {
                            Text(verbatim: TodayText.format(date, context: context, .dateTime.day().month(.wide).year()))
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        HStack {
                            Button("today.quality.resolve") { Task { await model.resolve(issue.id) } }
                                .buttonStyle(.bordered)
                            Button("today.quality.snooze") { Task { await model.snooze(issue.id) } }
                                .buttonStyle(.bordered)
                        }
                        .frame(minHeight: 44)
                    }
                    .padding(.vertical, 4)
                    .accessibilityElement(children: .contain)
                }
                if let error = model.writeError {
                    Text(verbatim: error.userMessage).foregroundStyle(Color("Coral"))
                }
                Section {
                    Button {
                        Task { await model.refresh() }
                    } label: {
                        HStack {
                            Text("today.quality.refresh")
                            if model.isRefreshing { Spacer(); ProgressView() }
                        }
                        .frame(minHeight: 44)
                    }
                    .disabled(model.isRefreshing)
                } footer: {
                    Text("today.quality.footer")
                }
            }
        } else {
            LoadingStateView()
        }
    }
}

// MARK: - Bilans

struct InsightSheet: View {
    let periodStart: DayKey?
    @Environment(\.fadioContext) private var context
    @Environment(TodayModel.self) private var shared: TodayModel?
    @Environment(AppRouter.self) private var router
    @Environment(\.dismiss) private var dismiss
    @State private var model: InsightsModel?

    var body: some View {
        NavigationStack {
            Group {
                if let model {
                    InsightsContent(model: model, openKeySettings: { router.present(.settings(.openAIKey)) })
                } else {
                    LoadingStateView()
                }
            }
            .navigationTitle(Text("today.insight.title"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { CloseToolbar(dismiss: dismiss) }
            .task {
                let memory = shared?.memory ?? TodayMemory(store: UserDefaultsTodayStore())
                let created = InsightsModel(context: context, memory: memory, periodStart: periodStart)
                model = created
                await created.load()
            }
        }
    }
}

private struct InsightsContent: View {
    let model: InsightsModel
    let openKeySettings: () -> Void
    @Environment(\.fadioContext) private var context

    var body: some View {
        if model.insights.value == nil, let error = model.insights.error {
            ErrorStateView(message: error.userMessage) { await model.load() }
        } else if let insights = model.insights.value {
            List {
                if model.insights.isStale {
                    StaleNotice().listRowBackground(Color.clear)
                }
                if insights.isEmpty {
                    ContentUnavailableView("today.insight.empty", systemImage: "text.bubble",
                                           description: Text("today.insight.empty.detail"))
                }
                ForEach(insights) { insight in
                    Section {
                        InsightBody(insight: insight)
                    } header: {
                        if let start = insight.periodStart {
                            Text(verbatim: periodLabel(start: start, end: insight.periodEnd, type: insight.periodType))
                        }
                    }
                }
                Section {
                    switch model.generation {
                    case .generating:
                        HStack { ProgressView(); Text("today.week.insight.generating") }
                    case .needsOpenAIKey:
                        Text("today.insight.needsKey").foregroundStyle(.secondary)
                        Button("today.insight.addKey", action: openKeySettings)
                    case .failed(let error):
                        Text(verbatim: error.userMessage).foregroundStyle(Color("Coral"))
                        generateButton
                    default:
                        generateButton
                    }
                } footer: {
                    Text("today.insight.footer")
                }
            }
        } else {
            LoadingStateView()
        }
    }

    private var generateButton: some View {
        Button("today.week.insight.generate") { Task { await model.generate() } }
            .frame(minHeight: 44)
    }

    private func periodLabel(start: String, end: String?, type: String?) -> String {
        guard let s = DayKey(String(start.prefix(10))) else { return start }
        let style = Date.FormatStyle.dateTime.day().month(.abbreviated)
        let first = TodayText.format(s, context: context, style)
        // Sans date de fin, un bilan hebdomadaire couvre sept jours : on affiche la période entière.
        let last = end.flatMap { DayKey(String($0.prefix(10))) }
            ?? (type?.lowercased().hasPrefix("week") == true ? s.adding(days: 6) : nil)
        if let last { return "\(first) – \(TodayText.format(last, context: context, style))" }
        return first
    }
}

/// Dates ISO renvoyées par l'API.
enum CelebrationDates {
    static func parse(_ text: String) -> Date? {
        let withFraction = ISO8601DateFormatter()
        withFraction.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return withFraction.date(from: text) ?? ISO8601DateFormatter().date(from: text)
    }
}
