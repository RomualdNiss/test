import SwiftUI
import FadioFeatures

// MARK: Badges

struct YouBadgesView: View {
    @Environment(\.fadioContext) private var context

    var body: some View {
        BadgesContent(model: BadgesModel(context: context))
    }
}

private struct BadgesContent: View {
    @State private var model: BadgesModel
    @Environment(AppModel.self) private var app
    @ScaledMetric private var cell: CGFloat = 104

    init(model: BadgesModel) {
        _model = State(wrappedValue: model)
    }

    var body: some View {
        YouLoadableContent(state: model.state, isEmpty: { $0.isEmpty }, retry: { await model.load() }) {
            YouEmptyView(title: "you.badges.empty.title", message: "you.badges.empty.message", symbol: "rosette")
        } content: { badges, stale in
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if stale { YouStaleNote() }
                    Text("you.badges.count \(model.unlockedCount) \(badges.count)")
                        .font(.headline)
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: cell), spacing: 12)], spacing: 12) {
                        ForEach(badges) { badge in
                            YouBadgeCell(badge: badge)
                        }
                    }
                }
                .padding()
            }
        }
        .scrollContentBackground(.hidden)
        .background(Color.fadioBackground)
        .navigationTitle("you.badges.title")
        .task(id: app.syncGeneration) { await model.load() }
    }
}

struct YouBadgeCell: View {
    let badge: Badge

    var body: some View {
        VStack(spacing: 6) {
            YouBadgeIcon(icon: badge.icon, unlocked: badge.isUnlocked)
            if let name = badge.name {
                Text(verbatim: name)
                    .font(.footnote.weight(.semibold))
                    .multilineTextAlignment(.center)
            }
            if badge.isUnlocked, let date = SocialTime.date(badge.unlockedAt) {
                Text(date, format: .dateTime.day().month(.abbreviated).year())
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            } else if let progress = badge.progress {
                FadioProgressBar(progress: min(max(progress, 0), 1), color: .fadioAmber, height: 6)
                Text(min(max(progress, 0), 1), format: .percent.precision(.fractionLength(0)))
                    .font(.caption2.weight(.bold))
                    .monospacedDigit()
                    .foregroundStyle(Color.fadioInk2)
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, minHeight: 120)
        .background(Color.fadioSurface, in: RoundedRectangle(cornerRadius: FadioRadius.card, style: .continuous))
        .fadioShadow()
        .opacity(badge.isUnlocked ? 1 : 0.55)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: badge.name ?? ""))
        .accessibilityValue(accessibilityState)
        .accessibilityHint(Text(verbatim: badge.description ?? ""))
    }

    private var accessibilityState: Text {
        if badge.isUnlocked { return Text("you.badges.unlocked") }
        if let progress = badge.progress {
            return Text("you.badges.locked") + Text(verbatim: ", ") + Text(min(max(progress, 0), 1), format: .percent.precision(.fractionLength(0)))
        }
        return Text("you.badges.locked")
    }
}

/// L'icône d'un badge : l'emoji du serveur s'il en donne un court, sinon une rosette.
struct YouBadgeIcon: View {
    let icon: String?
    let unlocked: Bool
    var symbol = "rosette"
    @ScaledMetric private var side: CGFloat = 44

    var body: some View {
        ZStack {
            Circle()
                .fill(unlocked ? Color.fadioAmber.opacity(0.22) : Color.fadioSurface2)
            if let icon, icon.count <= 2, !icon.contains("/") {
                Text(verbatim: icon).font(.title2)
            } else {
                Image(systemName: unlocked ? symbol : "lock.fill")
                    .font(.title3)
                    .foregroundStyle(unlocked ? Color.fadioAmberText : Color.fadioInk3)
            }
        }
        .frame(width: side, height: side)
        .accessibilityHidden(true)
    }
}

// MARK: Objectifs

struct YouObjectivesView: View {
    @Environment(\.fadioContext) private var context

    var body: some View {
        ObjectivesContent(model: ObjectivesModel(context: context))
    }
}

private struct ObjectivesContent: View {
    @State private var model: ObjectivesModel
    @State private var creating = false
    @State private var deleting: PerformanceObjective?
    @Environment(AppModel.self) private var app

    init(model: ObjectivesModel) {
        _model = State(wrappedValue: model)
    }

    var body: some View {
        YouLoadableContent(state: model.state, isEmpty: { $0.isEmpty && model.pending.isEmpty }, retry: { await model.load() }) {
            ContentUnavailableView {
                Label("you.objectives.empty.title", systemImage: "target")
            } description: {
                Text("you.objectives.empty.message")
            } actions: {
                Button("you.objectives.new") { creating = true }
                    .buttonStyle(.borderedProminent)
            }
        } content: { _, stale in
            List {
                // La note hors ligne reste posée sur le fond, comme dans les listes du domaine Séances.
                if stale { YouStaleNote().listRowBackground(Color.clear) }
                if !model.active.isEmpty || !model.pending.isEmpty {
                    Section("you.objectives.active") {
                        ForEach(model.pending) { pending in
                            YouObjectiveLine(title: pending.body.title, metric: pending.body.metric.rawValue,
                                          period: pending.body.period.rawValue, target: pending.body.target,
                                          current: nil, isPending: true)
                        }
                        ForEach(model.active) { objective in
                            line(objective)
                        }
                    }
                    .listRowBackground(Color.fadioSurface)
                }
                if !model.completed.isEmpty {
                    Section("you.objectives.completed") {
                        ForEach(model.completed) { objective in
                            line(objective)
                        }
                    }
                    .listRowBackground(Color.fadioSurface)
                }
            }
        }
        .fadioGroupedBackground()
        .navigationTitle("you.objectives.title")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button {
                    creating = true
                } label: {
                    Label("you.objectives.new", systemImage: "plus")
                }
            }
        }
        .sheet(isPresented: $creating) {
            NavigationStack {
                ObjectiveForm(model: model)
            }
        }
        .confirmationDialog("you.objectives.delete.confirm", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }), titleVisibility: .visible) {
            Button("you.objectives.delete", role: .destructive) {
                if let objective = deleting { Task { await model.delete(objective, label: YouSyncLabel.objective) } }
            }
            Button("action.cancel", role: .cancel) {}
        }
        .task(id: app.syncGeneration) { await model.load() }
        .youWriteErrorAlert($model.writeError)
    }

    private func line(_ objective: PerformanceObjective) -> some View {
        YouObjectiveLine(title: objective.title, metric: objective.metric, period: objective.period, target: objective.target,
                      current: objective.current, isPending: false, isCompleted: objective.isCompleted)
            .swipeActions {
                Button("you.objectives.delete", systemImage: "trash", role: .destructive) { deleting = objective }
            }
            .accessibilityActions {
                Button("you.objectives.delete") { deleting = objective }
            }
    }
}

struct YouObjectiveLine: View {
    let title: String?
    let metric: String?
    let period: String?
    let target: Double?
    let current: Double?
    let isPending: Bool
    var isCompleted = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(verbatim: title ?? "")
                    .font(.body.weight(.semibold))
                Spacer()
                if isPending {
                    Image(systemName: "clock")
                        .foregroundStyle(.secondary)
                        .accessibilityLabel(Text("you.objectives.pending"))
                } else if isCompleted {
                    Image(systemName: "checkmark.seal.fill")
                        .foregroundStyle(Color.fadioSuccessText)
                        .accessibilityLabel(Text("you.objectives.done"))
                }
            }
            HStack(spacing: 6) {
                Text(YouObjectiveText.metric(metric))
                if let period {
                    Text(verbatim: "·")
                    Text(YouObjectiveText.period(period))
                }
            }
            .font(.caption)
            .foregroundStyle(.secondary)
            if let target {
                if let current {
                    FadioProgressBar(progress: min(max(current / max(target, 1e-9), 0), 1),
                                     color: isCompleted ? .fadioSuccess : .fadioViolet)
                    Text("you.objectives.progress \(Format.whole(current)) \(Format.whole(target))")
                        .font(.caption)
                        .monospacedDigit()
                } else {
                    Text("you.objectives.target \(Format.whole(target))")
                        .font(.caption)
                }
            }
        }
        .padding(.vertical, 4)
        .opacity(isPending ? 0.6 : 1)
        .accessibilityElement(children: .combine)
    }
}

enum YouObjectiveText {
    static func metric(_ raw: String?) -> LocalizedStringKey {
        switch raw.flatMap(ObjectiveMetric.init(rawValue:)) {
        case .logDaysInPeriod: return "you.objectives.metric.logDays"
        case .hydrationDaysInPeriod: return "you.objectives.metric.hydrationDays"
        case .stepsDaysInPeriod: return "you.objectives.metric.stepsDays"
        case .macroDaysInPeriod: return "you.objectives.metric.macroDays"
        case .workoutsInPeriod: return "you.objectives.metric.workouts"
        case .mealsInPeriod: return "you.objectives.metric.meals"
        case .prInPeriod: return "you.objectives.metric.prs"
        case .volumeInPeriod: return "you.objectives.metric.volume"
        case .distanceInPeriod: return "you.objectives.metric.distance"
        case .durationInPeriod: return "you.objectives.metric.duration"
        case .e1rmBestInPeriod: return "you.objectives.metric.e1rm"
        case .none: return "you.objectives.metric.other"
        }
    }

    static func period(_ raw: String) -> LocalizedStringKey {
        switch ObjectivePeriod(rawValue: raw) {
        case .weekly: return "you.objectives.period.weekly"
        case .monthly: return "you.objectives.period.monthly"
        case .none: return "you.objectives.period.other"
        }
    }
}

/// Nouvel objectif : titre, métrique, cible, période (et exercice pour le 1RM).
private struct ObjectiveForm: View {
    let model: ObjectivesModel
    @Environment(\.dismiss) private var dismiss
    @State private var title = ""
    @State private var metric: ObjectiveMetric = .workoutsInPeriod
    @State private var target: Double = 3
    @State private var period: ObjectivePeriod = .weekly
    @State private var exercise: Exercise?
    @State private var choosingExercise = false

    private var body_: CreateObjectiveBody {
        CreateObjectiveBody(title: title.trimmingCharacters(in: .whitespacesAndNewlines), metric: metric, target: target,
                            metricRef: metric.requiresReference ? exercise?.id : nil, period: period)
    }

    var body: some View {
        Form {
            Section {
                TextField("you.objectives.form.title", text: $title)
            }
            .listRowBackground(Color.fadioSurface)
            Section {
                Picker("you.objectives.form.metric", selection: $metric) {
                    ForEach(ObjectiveMetric.allCases, id: \.self) { metric in
                        Text(YouObjectiveText.metric(metric.rawValue)).tag(metric)
                    }
                }
                if metric.requiresReference {
                    Button {
                        choosingExercise = true
                    } label: {
                        LabeledContent("you.objectives.form.exercise") {
                            if let name = exercise?.displayName {
                                Text(verbatim: name)
                            } else {
                                Text("you.objectives.form.chooseExercise")
                            }
                        }
                    }
                    .frame(minHeight: 44)
                }
                Picker("you.objectives.form.period", selection: $period) {
                    ForEach(ObjectivePeriod.allCases, id: \.self) { period in
                        Text(YouObjectiveText.period(period.rawValue)).tag(period)
                    }
                }
                LabeledContent("you.objectives.form.target") {
                    TextField("you.objectives.form.target", value: $target, format: .number)
                        .keyboardType(.decimalPad)
                        .multilineTextAlignment(.trailing)
                }
            } footer: {
                if metric.requiresReference {
                    Text("you.objectives.form.e1rmFooter")
                }
            }
            .listRowBackground(Color.fadioSurface)
        }
        .fadioGroupedBackground()
        .navigationTitle("you.objectives.new")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("action.cancel") { dismiss() }
            }
            ToolbarItem(placement: .confirmationAction) {
                Button("you.objectives.form.create") {
                    let body = body_
                    Task {
                        if await model.create(body, label: YouSyncLabel.objective) { dismiss() }
                    }
                }
                .disabled(!body_.isValid)
            }
        }
        .sheet(isPresented: $choosingExercise) {
            NavigationStack {
                ExercisePicker(selection: $exercise)
            }
        }
    }
}

/// Choix d'un exercice du catalogue (lecture avec cache ; la recherche filtre la liste reçue).
private struct ExercisePicker: View {
    @Binding var selection: Exercise?
    @Environment(\.fadioContext) private var context
    @Environment(\.dismiss) private var dismiss
    @State private var state: Loadable<[Exercise]> = .idle
    @State private var query = ""

    private var filtered: [Exercise] {
        let all = (state.value ?? []).filter { $0.archived != true }
        let q = query.trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty else { return all }
        return all.filter { ($0.displayName ?? "").localizedCaseInsensitiveContains(q) }
    }

    var body: some View {
        YouLoadableContent(state: state, isEmpty: { $0.isEmpty }, retry: { await load() }) {
            YouEmptyView(title: "you.objectives.form.noExercise", message: "you.objectives.form.noExerciseMessage", symbol: "dumbbell")
        } content: { _, _ in
            List(filtered) { exercise in
                Button {
                    selection = exercise
                    dismiss()
                } label: {
                    HStack {
                        Text(verbatim: exercise.displayName ?? "")
                        Spacer()
                        if exercise.id == selection?.id {
                            Image(systemName: "checkmark").foregroundStyle(Color.fadioVioletText)
                        }
                    }
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(exercise.id == selection?.id ? .isSelected : [])
                .listRowBackground(Color.fadioSurface)
            }
        }
        .fadioGroupedBackground()
        .searchable(text: $query)
        .navigationTitle("you.objectives.form.exercise")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("action.cancel") { dismiss() }
            }
        }
        .task { await load() }
    }

    private func load() async {
        state.startLoading()
        let result: Loadable<ExerciseCatalogPage> = await context.reader.load(Endpoints.exercises(), previous: .idle)
        switch result {
        case .loaded(let page, let stale):
            state = .loaded(page.exercises.sorted { ($0.displayName ?? "").localizedCaseInsensitiveCompare($1.displayName ?? "") == .orderedAscending }, isStale: stale)
        case .failed(let error, _):
            state = .failed(error, previous: state.value)
        default:
            break
        }
    }
}

// MARK: Classement

struct YouLeaderboardView: View {
    @Environment(\.fadioContext) private var context
    @Environment(AppModel.self) private var app

    var body: some View {
        LeaderboardContent(model: LeaderboardModel(context: context, currentUserID: app.profile?.id))
    }
}

private struct LeaderboardContent: View {
    @State private var model: LeaderboardModel
    @Environment(AppModel.self) private var app

    init(model: LeaderboardModel) {
        _model = State(wrappedValue: model)
    }

    var body: some View {
        VStack(spacing: 0) {
            Picker("you.leaderboard.period", selection: $model.days) {
                ForEach(LeaderboardModel.periods, id: \.self) { days in
                    Text("you.leaderboard.days \(days)").tag(days)
                }
            }
            .pickerStyle(.segmented)
            .padding()
            YouLoadableContent(state: model.state, isEmpty: { $0.isEmpty }, retry: { await model.load() }) {
                YouEmptyView(title: "you.leaderboard.empty.title", message: "you.leaderboard.empty.message", symbol: "trophy")
            } content: { entries, stale in
                List {
                    if stale { YouStaleNote().listRowBackground(Color.clear) }
                    ForEach(entries) { ranked in
                        HStack(spacing: 12) {
                            Text("you.leaderboard.rank \(ranked.rank)")
                                .font(.headline.monospacedDigit())
                                .frame(minWidth: 32)
                                .foregroundStyle(ranked.rank <= 3 ? Color.fadioAmberText : Color.fadioInk2)
                            YouPersonLine(person: ranked.entry.user.map(PersonRow.init))
                            Spacer()
                            if let value = ranked.entry.value {
                                Text(verbatim: Format.whole(value))
                                    .font(.body.monospacedDigit().weight(.semibold))
                            }
                        }
                        .listRowBackground(model.isMe(ranked) ? Color.fadioViolet.opacity(0.12) : Color.fadioSurface)
                        .accessibilityElement(children: .combine)
                        .accessibilityAddTraits(model.isMe(ranked) ? .isSelected : [])
                    }
                }
            }
        }
        .fadioGroupedBackground()
        .navigationTitle("you.leaderboard.title")
        .task(id: "\(model.days)-\(app.syncGeneration)") { await model.load() }
    }
}
