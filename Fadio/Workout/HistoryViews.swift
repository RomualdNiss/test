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
                Label("workout.offlineData", systemImage: "wifi.slash")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            ForEach(model.byMonth, id: \.month) { group in
                Section {
                    ForEach(group.sessions) { session in
                        NavigationLink(value: WorkoutSheet.session(id: session.id)) {
                            SessionRow(session: session)
                        }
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
                    Text(verbatim: group.month.isEmpty ? "—" : WorkoutText.month(group.month))
                }
            }
            if model.isLoadingMore {
                ProgressView().frame(maxWidth: .infinity)
            }
        }
        .overlay {
            if model.sessions.isEmpty {
                switch model.state {
                case .idle, .loading:
                    LoadingStateView()
                case .failed(let error, _):
                    ErrorStateView(message: error.userMessage) { await model.load() }
                case .loaded:
                    ContentUnavailableView("workout.history.empty", systemImage: "clock")
                }
            }
        }
        .refreshable { await model.load() }
    }
}

private struct SessionRow: View {
    let session: WorkoutSession

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(verbatim: session.name ?? String(localized: "workout.defaultName"))
                .font(.body.weight(.semibold))
            HStack(spacing: 8) {
                if let day = session.entryDay { Text(verbatim: WorkoutText.day(day)) }
                if let count = session.exerciseCount ?? session.exercises?.count {
                    Text("workout.history.exercises \(count)")
                }
                if let duration = session.durationSec, duration > 0 {
                    Text(verbatim: WorkoutText.duration(duration))
                }
            }
            .font(.caption)
            .foregroundStyle(.secondary)
        }
        .frame(minHeight: 44, alignment: .leading)
        .accessibilityElement(children: .combine)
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
        .task {
            if model == nil { model = WorkoutSessionDetailModel(context: context, sessionId: sessionId, resolver: WorkoutCenter.shared.resolver) }
            await model?.load()
        }
    }

    @ViewBuilder
    private func content(_ model: WorkoutSessionDetailModel) -> some View {
        if let session = model.session.value {
            List {
                if model.session.isStale {
                    Label("workout.offlineData", systemImage: "wifi.slash")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                if let totals = model.totals {
                    Section { TotalsGrid(totals: totals, duration: session.durationSec) }
                }
                ForEach(session.sortedExercises) { exercise in
                    Section {
                        ForEach(Array(exercise.sortedSets.enumerated()), id: \.element.id) { item in
                            HStack {
                                Text("workout.set.number \(item.offset + 1)")
                                    .foregroundStyle(.secondary)
                                if item.element.setTypeValue != .normal {
                                    Text(verbatim: WorkoutText.setType(item.element.setTypeValue))
                                        .font(.caption)
                                }
                                Spacer()
                                Text(verbatim: WorkoutText.setLine(weightKg: item.element.weightKg, reps: item.element.reps))
                                    .monospacedDigit()
                                    .foregroundStyle(item.element.isCompleted ? Color.primary : Color.secondary)
                            }
                            .accessibilityElement(children: .combine)
                        }
                    } header: {
                        HStack {
                            Text(verbatim: exercise.name ?? "—")
                            Spacer()
                            if let exerciseId = exercise.exerciseId {
                                NavigationLink(value: WorkoutSheet.exerciseProgress(exerciseId: exerciseId, name: exercise.name)) {
                                    Label("workout.progress.open", systemImage: "chart.line.uptrend.xyaxis")
                                        .labelStyle(.iconOnly)
                                        .frame(width: 44, height: 44)
                                }
                            }
                        }
                    }
                }
            }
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

/// Totaux d'une séance en tuiles.
struct TotalsGrid: View {
    let totals: WorkoutTotals
    let duration: Double?

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 130), spacing: 12)], spacing: 12) {
            if let duration, duration > 0 {
                tile("workout.totals.duration", WorkoutText.duration(duration))
            }
            tile("workout.totals.sets", totals.completedSets.formatted())
            tile("workout.totals.reps", totals.reps.formatted())
            tile("workout.totals.volume", Format.kg(totals.volumeKg))
        }
        .padding(.vertical, 4)
    }

    private func tile(_ title: LocalizedStringKey, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)
            Text(verbatim: value)
                .font(.title3.weight(.bold).monospacedDigit())
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(Color("Surface"), in: RoundedRectangle(cornerRadius: 12))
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
        .navigationTitle(Text(verbatim: name ?? String(localized: "workout.progress.title")))
        .task {
            if model == nil { model = ExerciseProgressModel(context: context, exerciseId: exerciseId) }
            await model?.load()
        }
    }

    @ViewBuilder
    private func content(_ model: ExerciseProgressModel) -> some View {
        let points = model.chartPoints
        List {
            if model.progression.isStale {
                Label("workout.offlineData", systemImage: "wifi.slash")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            if !points.isEmpty {
                Section("workout.progress.chart") {
                    ProgressChart(points: points)
                        .frame(height: 220)
                        .padding(.vertical, 8)
                    HStack(spacing: 16) {
                        Label("workout.progress.e1rm", systemImage: "circle.fill")
                            .foregroundStyle(Color.accentColor)
                        Label("workout.progress.bestWeight", systemImage: "square.fill")
                            .foregroundStyle(Color("Sky"))
                    }
                    .font(.caption)
                    .accessibilityHidden(true)
                }
            }
            if let best = model.progression.value?.bestEstimatedOneRepMaxKg {
                LabeledContent("workout.progress.best1rm") { Text(verbatim: Format.kg(best)) }
            }
            if !model.records.isEmpty {
                Section("workout.progress.records") {
                    ForEach(model.records) { record in
                        HStack {
                            VStack(alignment: .leading) {
                                Text(verbatim: recordTitle(record))
                                if let day = record.achievedDay {
                                    Text(verbatim: WorkoutText.day(day))
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                            }
                            Spacer()
                            Text(verbatim: recordValue(record))
                                .font(.body.weight(.semibold).monospacedDigit())
                        }
                        .accessibilityElement(children: .combine)
                    }
                }
            }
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

    private func recordTitle(_ record: PersonalRecord) -> String {
        switch record.type?.lowercased() {
        case "weight", "max_weight": return String(localized: "workout.record.weight")
        case "e1rm", "estimated_1rm", "one_rep_max": return String(localized: "workout.record.e1rm")
        case "reps", "max_reps": return String(localized: "workout.record.reps")
        case "volume": return String(localized: "workout.record.volume")
        default: return record.exerciseName ?? String(localized: "workout.record.generic")
        }
    }

    private func recordValue(_ record: PersonalRecord) -> String {
        if let weight = record.weightKg, let reps = record.reps { return WorkoutText.setLine(weightKg: weight, reps: reps) }
        if let e1rm = record.estimatedOneRepMaxKg { return Format.kg(e1rm) }
        if let value = record.value {
            return record.type?.lowercased().contains("rep") == true ? Format.whole(value) : Format.kg(value)
        }
        return "—"
    }
}

private struct ProgressChart: View {
    let points: [ProgressionPoint]

    var body: some View {
        Chart {
            ForEach(Array(points.enumerated()), id: \.offset) { item in
                if let day = item.element.day, let date = date(day) {
                    if let e1rm = item.element.estimatedOneRepMaxKg {
                        LineMark(x: .value(String(localized: "workout.chart.date"), date),
                                 y: .value(String(localized: "workout.chart.kg"), e1rm),
                                 series: .value(String(localized: "workout.chart.series"), String(localized: "workout.progress.e1rm")))
                            .foregroundStyle(Color.accentColor)
                            .symbol(.circle)
                    }
                    if let best = item.element.bestWeightKg {
                        LineMark(x: .value(String(localized: "workout.chart.date"), date),
                                 y: .value(String(localized: "workout.chart.kg"), best),
                                 series: .value(String(localized: "workout.chart.series"), String(localized: "workout.progress.bestWeight")))
                            .foregroundStyle(Color("Sky"))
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
