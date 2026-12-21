import SwiftUI
import Charts
import FadioFeatures

/// L'historique des séances terminées.
struct WorkoutHistoryView: View {
    @Environment(\.fadioContext) private var context
    @Environment(AppModel.self) private var app
    @State private var model: WorkoutHistoryModel?

    var body: some View {
        Group {
            if let model {
                list(model)
            } else {
                LoadingStateView()
            }
        }
        .background(Color.fadioBackground)
        .navigationTitle("workout.history.title")
        .task(id: app.syncGeneration) {
            if model == nil { model = WorkoutHistoryModel(context: context) }
            await model?.load()
        }
    }

    @ViewBuilder
    private func list(_ model: WorkoutHistoryModel) -> some View {
        List {
            if model.isStale {
                WorkoutStaleNotice()
            }
            ForEach(model.byMonth, id: \.month) { group in
                Section {
                    ForEach(group.sessions) { session in
                        NavigationLink(value: WorkoutSheet.session(id: session.id)) {
                            SessionRow(session: session)
                        }
                        .listRowBackground(Color.fadioSurface)
                        .swipeActions {
                            Button("workout.session.delete", role: .destructive) {
                                Task { try? await model.remove(session) }
                            }
                        }
                        .task {
                            if session.id == model.sessions.last?.id { await model.loadMore() }
                        }
                    }
                } header: {
                    HStack(alignment: .firstTextBaseline) {
                        Text(verbatim: group.month.isEmpty ? "—" : WorkoutText.month(group.month))
                            .font(.headline)
                            .foregroundStyle(Color.fadioInk)
                        Spacer()
                        Text("workout.history.sessions \(group.sessions.count)")
                            .font(.caption.weight(.semibold).monospacedDigit())
                            .foregroundStyle(Color.fadioInk2)
                    }
                    .textCase(nil)
                    .accessibilityElement(children: .combine)
                    .accessibilityAddTraits(.isHeader)
                }
            }
            if model.isLoadingMore {
                ProgressView()
                    .frame(maxWidth: .infinity)
                    .listRowBackground(Color.clear)
            }
        }
        .workoutListBackground()
        .overlay {
            if model.sessions.isEmpty {
                switch model.state {
                case .idle, .loading:
                    LoadingStateView()
                case .failed(let error, _):
                    ErrorStateView(message: error.userMessage) { await model.load() }
                case .loaded:
                    ContentUnavailableView {
                        VStack(spacing: FadioSpacing.s) {
                            MascotView(pose: .tip, size: 96)
                            Text("workout.history.empty")
                        }
                    }
                    .background(Color.fadioBackground)
                }
            }
        }
        .refreshable { await model.load() }
    }
}

private struct SessionRow: View {
    let session: WorkoutSession

    var body: some View {
        HStack(spacing: FadioSpacing.s) {
            FadioIconBadge(systemName: "figure.strengthtraining.traditional", color: .fadioCoral, size: 40)
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: session.name ?? String(localized: "workout.defaultName"))
                    .font(.body.weight(.semibold))
                    .foregroundStyle(Color.fadioInk)
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: FadioSpacing.xs) { details }
                    VStack(alignment: .leading, spacing: 2) { details }
                }
                .font(.caption.monospacedDigit())
                .foregroundStyle(Color.fadioInk2)
            }
        }
        .frame(minHeight: 52, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private var details: some View {
        if let day = session.entryDay { Text(verbatim: WorkoutText.day(day)) }
        if let count = session.exerciseCount ?? session.exercises?.count {
            Text("workout.history.exercises \(count)")
        }
        if let duration = session.durationSec, duration > 0 {
            Text(verbatim: WorkoutText.duration(duration))
        }
    }
}

/// Une séance passée : totaux, exercices et séries.
struct WorkoutSessionDetailView: View {
    let sessionId: String

    @Environment(\.fadioContext) private var context
    @Environment(\.dismiss) private var dismiss
    @State private var model: WorkoutSessionDetailModel?
    @State private var confirmDelete = false

    var body: some View {
        Group {
            if let model {
                content(model)
            } else {
                LoadingStateView()
            }
        }
        .background(Color.fadioBackground)
        .task {
            if model == nil { model = WorkoutSessionDetailModel(context: context, sessionId: sessionId, resolver: WorkoutCenter.shared.resolver) }
            await model?.load()
        }
    }

    @ViewBuilder
    private func content(_ model: WorkoutSessionDetailModel) -> some View {
        if let session = model.session.value {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: FadioSpacing.m) {
                    if model.session.isStale {
                        WorkoutStaleNotice()
                    }
                    if let day = session.entryDay {
                        Text(verbatim: WorkoutText.day(day))
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(Color.fadioInk2)
                    }
                    if let totals = model.totals {
                        TotalsGrid(totals: totals, duration: session.durationSec)
                    }
                    ForEach(session.sortedExercises) { exercise in
                        SessionExerciseCard(exercise: exercise)
                    }
                }
                .padding(.horizontal)
                .padding(.bottom, FadioSpacing.xxl)
            }
            .refreshable { await model.load() }
            .navigationTitle(Text(verbatim: session.name ?? String(localized: "workout.defaultName")))
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button(role: .destructive) {
                        confirmDelete = true
                    } label: {
                        Label("workout.session.delete", systemImage: "trash")
                    }
                }
            }
            .confirmationDialog("workout.session.delete.confirm", isPresented: $confirmDelete, titleVisibility: .visible) {
                Button("workout.session.delete", role: .destructive) {
                    Task {
                        try? await model.delete()
                        dismiss()
                    }
                }
            }
        } else if case .failed(let error, _) = model.session {
            ErrorStateView(message: error.userMessage) { await model.load() }
        } else {
            LoadingStateView()
        }
    }
}

/// Un exercice d'une séance passée : son nom, le lien vers sa progression, ses séries.
private struct SessionExerciseCard: View {
    let exercise: SessionExercise

    var body: some View {
        FadioCard(spacing: FadioSpacing.xs) {
            HStack(spacing: FadioSpacing.s) {
                FadioIconBadge(systemName: "dumbbell.fill", color: .fadioCoral, size: 32)
                Text(verbatim: exercise.name ?? "—")
                    .font(.headline)
                    .foregroundStyle(Color.fadioInk)
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: FadioSpacing.xs)
                if let exerciseId = exercise.exerciseId {
                    NavigationLink(value: WorkoutSheet.exercise(exerciseId: exerciseId, name: exercise.name)) {
                        Image(systemName: "chart.line.uptrend.xyaxis")
                            .font(.subheadline.weight(.bold))
                            .foregroundStyle(Color.fadioVioletText)
                            .frame(width: 44, height: 44)
                            .background(Color.fadioViolet.opacity(0.12), in: Circle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(Text("workout.progress.open"))
                }
            }
            ForEach(Array(exercise.sortedSets.enumerated()), id: \.element.id) { item in
                HistorySetRow(number: item.offset + 1, set: item.element)
            }
        }
    }
}

/// Une série passée : rang, type, charge × répétitions, effort et coche.
private struct HistorySetRow: View {
    let number: Int
    let set: WorkoutSet

    private var checkSymbol: String { self.set.isCompleted ? "checkmark.circle.fill" : "circle" }

    var body: some View {
        HStack(spacing: FadioSpacing.s) {
            Text(verbatim: String(number))
                .font(.subheadline.weight(.bold).monospacedDigit())
                .foregroundStyle(Color.fadioInk2)
                .frame(width: 28, height: 28)
                .background(Color.fadioSurface2, in: Circle())
                .accessibilityHidden(true)
            Text("workout.set.number \(number)")
                .font(.subheadline)
                .foregroundStyle(Color.fadioInk2)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            if set.setTypeValue != .normal {
                Text(verbatim: WorkoutText.setType(set.setTypeValue))
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Color.fadioSkyText)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(Color.fadioSky.opacity(0.15), in: Capsule())
            }
            Spacer(minLength: FadioSpacing.xs)
            if let rpe = set.rpe {
                Text("workout.set.rpe \(Format.whole(rpe))")
                    .font(.caption.weight(.semibold).monospacedDigit())
                    .foregroundStyle(Color.fadioCoralText)
            }
            Text(verbatim: WorkoutText.setLine(weightKg: set.weightKg, reps: set.reps))
                .font(.body.weight(.semibold).monospacedDigit())
                .foregroundStyle(set.isCompleted ? Color.fadioInk : Color.fadioInk3)
            Image(systemName: checkSymbol)
                .foregroundStyle(set.isCompleted ? Color.fadioSuccessText : Color.fadioInk3)
                .accessibilityHidden(true)
        }
        .frame(minHeight: 44)
        .accessibilityElement(children: .combine)
    }
}

/// Totaux d'une séance en tuiles.
struct TotalsGrid: View {
    let totals: WorkoutTotals
    let duration: Double?

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 140), spacing: FadioSpacing.s)], spacing: FadioSpacing.s) {
            if let duration, duration > 0 {
                tile("workout.totals.duration", WorkoutText.duration(duration), symbol: "clock.fill", color: .fadioViolet)
            }
            tile("workout.totals.sets", totals.completedSets.formatted(), symbol: "square.stack.3d.up.fill", color: .fadioCoral)
            tile("workout.totals.reps", totals.reps.formatted(), symbol: "repeat", color: .fadioSky)
            tile("workout.totals.volume", WorkoutText.volume(totals.volumeKg), symbol: "scalemass.fill", color: .fadioCoral)
        }
    }

    private func tile(_ title: LocalizedStringKey, _ value: String, symbol: String, color: Color) -> some View {
        VStack(alignment: .leading, spacing: FadioSpacing.xs) {
            HStack(spacing: FadioSpacing.xs) {
                FadioIconBadge(systemName: symbol, color: color, size: 26)
                Text(title)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Color.fadioInk2)
            }
            Text(verbatim: value)
                .font(.system(.title2, design: .rounded).weight(.bold).monospacedDigit())
                .foregroundStyle(Color.fadioInk)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(FadioSpacing.s)
        .background(Color.fadioSurface, in: RoundedRectangle(cornerRadius: FadioRadius.card, style: .continuous))
        .fadioShadow()
        .accessibilityElement(children: .combine)
    }
}

/// La progression d'un exercice : 1RM estimé et meilleure charge dans le temps, records.
struct ExerciseProgressView: View {
    let exerciseId: String
    let name: String?

    @Environment(\.fadioContext) private var context
    @State private var model: ExerciseProgressModel?

    var body: some View {
        Group {
            if let model {
                content(model)
            } else {
                LoadingStateView()
            }
        }
        .background(Color.fadioBackground)
        .navigationTitle(Text(verbatim: name ?? String(localized: "workout.progress.title")))
        .task {
            if model == nil { model = ExerciseProgressModel(context: context, exerciseId: exerciseId) }
            await model?.load()
        }
    }

    @ViewBuilder
    private func content(_ model: ExerciseProgressModel) -> some View {
        let points = model.chartPoints
        ScrollView {
            LazyVStack(alignment: .leading, spacing: FadioSpacing.m) {
                if model.progression.isStale {
                    WorkoutStaleNotice()
                }
                if let best = model.progression.value?.bestEstimatedOneRepMaxKg {
                    FadioCard(style: .tinted(.fadioAmber)) {
                        HStack(spacing: FadioSpacing.s) {
                            FadioIconBadge(systemName: "trophy.fill", color: .fadioAmber, size: 40)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("workout.progress.best1rm")
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(Color.fadioInk2)
                                Text(verbatim: Format.kg(best))
                                    .font(.system(.largeTitle, design: .rounded).weight(.bold).monospacedDigit())
                                    .foregroundStyle(Color.fadioAmberText)
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.6)
                            }
                        }
                    }
                    .accessibilityElement(children: .combine)
                }
                if !points.isEmpty {
                    FadioCard {
                        FadioSectionHeader("workout.progress.chart")
                        ProgressChart(points: points)
                            .frame(height: 220)
                        HStack(spacing: FadioSpacing.m) {
                            Label("workout.progress.e1rm", systemImage: "circle.fill")
                                .foregroundStyle(Color.fadioVioletText)
                            Label("workout.progress.bestWeight", systemImage: "square.fill")
                                .foregroundStyle(Color.fadioSkyText)
                        }
                        .font(.caption.weight(.semibold))
                        .accessibilityHidden(true)
                    }
                }
                if !model.records.isEmpty {
                    FadioCard {
                        FadioSectionHeader("workout.progress.records")
                        ForEach(model.records) { record in
                            WorkoutRecordRow(record: record, showsExercise: false)
                        }
                    }
                }
            }
            .padding(.horizontal)
            .padding(.bottom, FadioSpacing.xxl)
        }
        .overlay {
            if points.isEmpty && model.records.isEmpty {
                switch model.progression {
                case .idle, .loading:
                    LoadingStateView()
                case .failed(let error, nil):
                    ErrorStateView(message: error.userMessage) { await model.load() }
                default:
                    ContentUnavailableView("workout.progress.empty", systemImage: "chart.line.uptrend.xyaxis")
                }
            }
        }
        .refreshable { await model.load() }
    }
}

struct ProgressChart: View {
    let points: [ProgressionPoint]

    var body: some View {
        Chart {
            ForEach(Array(points.enumerated()), id: \.offset) { item in
                if let day = item.element.day, let date = date(day) {
                    if let e1rm = item.element.estimatedOneRepMaxKg {
                        LineMark(x: .value(String(localized: "workout.chart.date"), date),
                                 y: .value(String(localized: "workout.chart.kg"), e1rm),
                                 series: .value(String(localized: "workout.chart.series"), String(localized: "workout.progress.e1rm")))
                            .foregroundStyle(Color.fadioViolet)
                            .symbol(.circle)
                    }
                    if let best = item.element.bestWeightKg {
                        LineMark(x: .value(String(localized: "workout.chart.date"), date),
                                 y: .value(String(localized: "workout.chart.kg"), best),
                                 series: .value(String(localized: "workout.chart.series"), String(localized: "workout.progress.bestWeight")))
                            .foregroundStyle(Color.fadioSky)
                            .symbol(.square)
                            .lineStyle(StrokeStyle(lineWidth: 2, dash: [4, 3]))
                    }
                }
            }
        }
        .chartYScale(domain: .automatic(includesZero: false))
        .chartLegend(.hidden)
        .accessibilityLabel(Text("workout.progress.chart"))
    }

    private func date(_ day: DayKey) -> Date? {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC") ?? .current
        return calendar.date(from: DateComponents(year: day.year, month: day.month, day: day.day))
    }
}

// MARK: Habillage commun des listes du domaine (refonte, lot 3)

extension View {
    /// Une liste ou un formulaire au fond lavande : les lignes se posent sur la surface des cartes.
    func workoutListBackground() -> some View {
        self
            .scrollContentBackground(.hidden)
            .background(Color.fadioBackground)
    }
}

/// Une ligne de lien d'une liste : pastille d'icône colorée et titre.
struct WorkoutLinkLabel: View {
    let title: LocalizedStringKey
    let symbol: String
    var color: Color = .fadioViolet

    var body: some View {
        HStack(spacing: FadioSpacing.s) {
            FadioIconBadge(systemName: symbol, color: color, size: 32)
            Text(title)
                .font(.body.weight(.semibold))
                .foregroundStyle(Color.fadioInk)
                .multilineTextAlignment(.leading)
            Spacer(minLength: 0)
        }
        .frame(minHeight: 44, alignment: .leading)
        .contentShape(Rectangle())
    }
}

/// Le bandeau « données hors ligne » en tête d'un écran du domaine.
struct WorkoutStaleNotice: View {
    var body: some View {
        Label("workout.offlineData", systemImage: "wifi.slash")
            .font(.footnote.weight(.semibold))
            .foregroundStyle(Color.fadioInk2)
            .listRowBackground(Color.clear)
    }
}
