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
    @State private var opened: Badge?
    @Environment(AppModel.self) private var app
    @ScaledMetric private var cell: CGFloat = 100

    init(model: BadgesModel) {
        _model = State(wrappedValue: model)
    }

    var body: some View {
        YouLoadableContent(state: model.state, isEmpty: { $0.isEmpty }, retry: { await model.load() }) {
            YouEmptyView(title: "you.badges.empty.title", message: "you.badges.empty.message", symbol: "rosette")
        } content: { badges, stale in
            ScrollView {
                VStack(alignment: .leading, spacing: FadioSpacing.m) {
                    if stale { YouStaleNote() }
                    Text("you.badges.count \(model.unlockedCount) \(badges.count)")
                        .font(.headline)
                    section("you.badges.section.unlocked", model.unlocked)
                    section("you.badges.section.locked", model.locked)
                    section("you.badges.section.mystery", model.mysteries, note: "you.badges.section.mystery.note")
                }
                .padding()
            }
        }
        .scrollContentBackground(.hidden)
        .background(Color.fadioBackground)
        .navigationTitle("you.badges.title")
        .sheet(item: $opened) { BadgeDetailSheet(badge: $0).fontDesign(.rounded) }
        .task(id: app.syncGeneration) { await model.load() }
    }

    @ViewBuilder
    private func section(_ title: LocalizedStringKey, _ badges: [Badge], note: LocalizedStringKey? = nil) -> some View {
        if !badges.isEmpty {
            FadioSectionHeader(title)
            if let note {
                Text(note)
                    .font(.subheadline)
                    .foregroundStyle(Color.fadioInk2)
            }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: cell), spacing: FadioSpacing.s)], spacing: FadioSpacing.s) {
                ForEach(badges) { badge in
                    Button {
                        opened = badge
                    } label: {
                        YouBadgeCell(badge: badge)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }
}

extension Badge {
    var look: BadgeMedal.Look { isUnlocked ? .earned : (isSecret ? .mystery : .locked) }
}

struct YouBadgeCell: View {
    let badge: Badge

    var body: some View {
        VStack(spacing: FadioSpacing.xxs) {
            BadgeMedal(art: badge.art, tier: badge.tierValue, look: badge.look)
            title
                .font(.footnote.weight(.semibold))
                .foregroundStyle(badge.isUnlocked ? Color.fadioInk : Color.fadioInk2)
                .multilineTextAlignment(.center)
            if badge.isUnlocked, let date = SocialTime.date(badge.unlockedAt) {
                Text(date, format: .dateTime.day().month(.abbreviated).year())
                    .font(.caption2)
                    .foregroundStyle(Color.fadioInk2)
            } else if !badge.isMystery, let progress = badge.progress {
                FadioProgressBar(progress: min(max(progress, 0), 1), color: .fadioAmber, height: 6)
                Text(min(max(progress, 0), 1), format: .percent.precision(.fractionLength(0)))
                    .font(.caption2.weight(.bold))
                    .monospacedDigit()
                    .foregroundStyle(Color.fadioInk2)
            }
        }
        .padding(FadioSpacing.xs)
        .frame(maxWidth: .infinity, minHeight: 132, maxHeight: .infinity, alignment: .top)
        .background(Color.fadioSurface, in: RoundedRectangle(cornerRadius: FadioRadius.card, style: .continuous))
        .fadioShadow()
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityValue(accessibilityState)
    }

    private var title: Text {
        badge.isMystery ? Text("you.badges.mystery") : Text(verbatim: badge.name ?? "")
    }

    private var accessibilityState: Text {
        if badge.isUnlocked { return Text("you.badges.unlocked") }
        if !badge.isMystery, let progress = badge.progress {
            return Text("you.badges.locked") + Text(verbatim: ", ") + Text(min(max(progress, 0), 1), format: .percent.precision(.fractionLength(0)))
        }
        return Text("you.badges.locked")
    }
}

/// La fiche d'un badge : comment on le gagne, ou quand on l'a eu. Un badge mystère ne donne qu'un indice.
private struct BadgeDetailSheet: View {
    let badge: Badge
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: FadioSpacing.s) {
                    BadgeMedal(art: badge.art, tier: badge.tierValue, look: badge.look, size: 112)
                    Group {
                        if badge.isMystery { Text("you.badges.mystery") } else { Text(verbatim: badge.name ?? "") }
                    }
                    .font(.title2.weight(.heavy))
                    .foregroundStyle(Color.fadioInk)
                    .accessibilityAddTraits(.isHeader)
                    Group {
                        if badge.isMystery {
                            Text(badge.isAboutADay ? LocalizedStringKey("you.badges.mystery.hint.day") : LocalizedStringKey("you.badges.mystery.hint.other"))
                        } else if let description = badge.description, !description.isEmpty {
                            Text(verbatim: description)
                        }
                    }
                    .font(.body)
                    .foregroundStyle(Color.fadioInk2)
                    if !badge.isMystery { facts }
                    if badge.isUnlocked, let date = SocialTime.date(badge.unlockedAt) {
                        Text("you.badges.unlockedOn \(date.formatted(.dateTime.day().month(.wide).year()))")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(Color.fadioSuccessText)
                    }
                }
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)
                .padding(FadioSpacing.xl)
            }
            .background(Color.fadioBackground)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("action.ok") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    @ViewBuilder private var facts: some View {
        HStack(spacing: FadioSpacing.xs) {
            if let tier = badge.tierValue {
                Text(tier.name).modifier(BadgeFact(ring: tier.color))
            }
            if let xp = badge.xpReward, xp > 0 {
                Text(verbatim: "+\(Format.whole(xp)) XP").modifier(BadgeFact(ring: .fadioTrack))
            }
        }
    }
}

private struct BadgeFact: ViewModifier {
    let ring: Color

    func body(content: Content) -> some View {
        content
            .font(.footnote.weight(.bold))
            .foregroundStyle(Color.fadioInk)
            .padding(.horizontal, FadioSpacing.s)
            .padding(.vertical, FadioSpacing.xxs)
            .background(Color.fadioSurface, in: Capsule())
            .overlay(Capsule().strokeBorder(ring, lineWidth: 1.5))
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
