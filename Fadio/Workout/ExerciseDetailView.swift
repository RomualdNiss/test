import SwiftUI
import Charts
import FadioFeatures

/// La fiche d'un exercice (refonte, lot 3) : Technique, Progression, Historique, Réglages.
struct ExerciseDetailView: View {
    let exerciseId: String
    let name: String?
    var initialTab: ExerciseDetailModel.Tab = .technique

    @Environment(\.fadioContext) private var context
    @Environment(AppModel.self) private var app
    @State private var center = WorkoutCenter.shared
    @State private var model: ExerciseDetailModel?
    @State private var tab: ExerciseDetailModel.Tab = .technique
    @State private var tabChosen = false

    var body: some View {
        Group {
            if let model {
                content(model)
            } else {
                LoadingStateView()
            }
        }
        .background(Color.fadioBackground)
        .navigationTitle(Text(verbatim: model?.exercise?.displayName ?? name ?? String(localized: "workout.exercise.title")))
        .navigationBarTitleDisplayMode(.inline)
        .task(id: app.syncGeneration) {
            if !tabChosen {
                tab = initialTab
                tabChosen = true
            }
            if model == nil {
                model = ExerciseDetailModel(context: context, exerciseId: exerciseId,
                                            catalogExercise: center.catalog?.exercise(id: exerciseId))
            }
            await model?.load()
        }
    }

    @ViewBuilder
    private func content(_ model: ExerciseDetailModel) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: FadioSpacing.m) {
                Picker("workout.exercise.tabs", selection: $tab) {
                    Text("workout.exercise.tab.technique").tag(ExerciseDetailModel.Tab.technique)
                    Text("workout.exercise.tab.progress").tag(ExerciseDetailModel.Tab.progress)
                    Text("workout.exercise.tab.history").tag(ExerciseDetailModel.Tab.history)
                    Text("workout.exercise.tab.settings").tag(ExerciseDetailModel.Tab.settings)
                }
                .pickerStyle(.segmented)

                if model.progression.isStale {
                    Label("workout.offlineData", systemImage: "wifi.slash")
                        .font(.footnote)
                        .foregroundStyle(Color.fadioInk2)
                }

                if model.exercise == nil, let error = model.progression.error {
                    ErrorStateView(message: error.userMessage) { await model.load() }
                        .frame(minHeight: 320)
                } else {
                    switch tab {
                    case .technique:
                        ExerciseTechniqueTab(model: model)
                    case .progress:
                        ExerciseProgressTab(model: model)
                    case .history:
                        ExerciseHistoryTab(model: model)
                    case .settings:
                        ExerciseSettingsTab(model: model)
                    }
                }
            }
            .padding(.horizontal)
            .padding(.bottom, FadioSpacing.xxl)
        }
        .refreshable { await model.load() }
    }
}

// MARK: Technique

private struct ExerciseTechniqueTab: View {
    let model: ExerciseDetailModel

    var body: some View {
        let exercise = model.exercise
        let technique = model.technique(languages: Locale.preferredLanguages)
        VStack(alignment: .leading, spacing: FadioSpacing.m) {
            ExerciseGIFView(exercise: exercise)
                .frame(maxWidth: .infinity)
                .frame(height: 240)
                .fadioShadow()

            if let technique, !(technique.primaryMuscles.isEmpty && technique.secondaryMuscles.isEmpty) {
                FadioCard {
                    FadioSectionHeader("workout.exercise.muscles")
                    MuscleChips(title: "workout.exercise.primary", muscles: technique.primaryMuscles, color: .fadioViolet)
                    if !technique.secondaryMuscles.isEmpty {
                        MuscleChips(title: "workout.exercise.secondary", muscles: technique.secondaryMuscles, color: .fadioCoral)
                    }
                    if let equipment = technique.equipment, !equipment.isEmpty {
                        Label {
                            Text(verbatim: WorkoutText.equipment(equipment))
                        } icon: {
                            Image(systemName: "dumbbell")
                        }
                        .font(.subheadline)
                        .foregroundStyle(Color.fadioInk2)
                    }
                }
            }

            FadioCard {
                FadioSectionHeader("workout.exercise.steps")
                if let technique, !technique.steps.isEmpty {
                    ForEach(Array(technique.steps.enumerated()), id: \.offset) { item in
                        HStack(alignment: .firstTextBaseline, spacing: FadioSpacing.s) {
                            Text(verbatim: String(item.offset + 1))
                                .font(.subheadline.weight(.bold).monospacedDigit())
                                .foregroundStyle(Color.white)
                                .frame(width: 26, height: 26)
                                .background(Color.fadioViolet, in: Circle())
                                .accessibilityHidden(true)
                            Text(verbatim: item.element)
                                .font(.body)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .accessibilityElement(children: .combine)
                        .accessibilityLabel(Text("workout.exercise.step \(item.offset + 1) \(item.element)"))
                    }
                } else if let text = technique?.text {
                    Text(verbatim: text)
                        .fixedSize(horizontal: false, vertical: true)
                } else if model.progression.value == nil && model.progression.error == nil {
                    ProgressView()
                        .frame(maxWidth: .infinity)
                } else {
                    Text("workout.exercise.noSteps")
                        .foregroundStyle(Color.fadioInk2)
                }
            }

            FadioCard(style: .tinted(.fadioAmber)) {
                Label("workout.exercise.tip.title", systemImage: "lightbulb")
                    .font(.headline)
                    .foregroundStyle(Color.fadioAmberText)
                Text("workout.exercise.tip.body")
                    .font(.subheadline)
                    .fixedSize(horizontal: false, vertical: true)
            }

            if let source = technique?.attribution, !source.isEmpty {
                Text("workout.exercise.source \(source)")
                    .font(.caption)
                    .foregroundStyle(Color.fadioInk3)
            }
        }
    }
}

/// Les muscles d'un exercice, en pastilles (principaux violet, secondaires corail).
private struct MuscleChips: View {
    let title: LocalizedStringKey
    let muscles: [String]
    let color: Color

    var body: some View {
        VStack(alignment: .leading, spacing: FadioSpacing.xxs) {
            Text(title)
                .font(.caption.weight(.semibold))
                .foregroundStyle(Color.fadioInk2)
            ViewThatFits(in: .horizontal) {
                HStack(spacing: FadioSpacing.xs) { chips }
                VStack(alignment: .leading, spacing: FadioSpacing.xs) { chips }
            }
        }
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private var chips: some View {
        ForEach(muscles, id: \.self) { muscle in
            Text(verbatim: WorkoutText.muscle(muscle))
                .font(.subheadline.weight(.semibold))
                .padding(.horizontal, FadioSpacing.s)
                .padding(.vertical, 6)
                .background(color.opacity(0.18), in: Capsule())
                .overlay(Capsule().stroke(color, lineWidth: 1))
        }
    }
}

// MARK: Progression

private struct ExerciseProgressTab: View {
    let model: ExerciseDetailModel

    var body: some View {
        let points = model.chartPoints
        VStack(alignment: .leading, spacing: FadioSpacing.m) {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: FadioSpacing.s) { tiles }
                VStack(spacing: FadioSpacing.s) { tiles }
            }
            if points.isEmpty {
                FadioCard {
                    if model.progression.value == nil && model.progression.error == nil {
                        ProgressView().frame(maxWidth: .infinity)
                    } else {
                        Label("workout.progress.empty", systemImage: "chart.line.uptrend.xyaxis")
                            .foregroundStyle(Color.fadioInk2)
                    }
                }
            } else {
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
                    .font(.caption)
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
    }

    @ViewBuilder
    private var tiles: some View {
        WorkoutStatTile(title: "workout.progress.best1rm", value: model.bestOneRepMaxKg.map(Format.kg) ?? "—", color: .fadioVioletText)
        WorkoutStatTile(title: "workout.progress.maxWeight", value: model.maxWeightKg.map(Format.kg) ?? "—", color: .fadioCoralText)
        WorkoutStatTile(title: "workout.progress.change", value: changeText, color: .fadioSuccessText)
    }

    private var changeText: String {
        guard let change = model.oneRepMaxChangeKg else { return "—" }
        return (change > 0 ? "+" : "") + Format.kg(change)
    }
}

/// Une valeur clé, avec son titre (tuile de la fiche, de la charge…).
struct WorkoutStatTile: View {
    let title: LocalizedStringKey
    let value: String
    var color: Color = .fadioInk

    var body: some View {
        VStack(alignment: .leading, spacing: FadioSpacing.xxs) {
            Text(title)
                .font(.caption.weight(.semibold))
                .foregroundStyle(Color.fadioInk2)
                .lineLimit(2)
            Text(verbatim: value)
                .font(.title3.weight(.bold).monospacedDigit())
                .foregroundStyle(color)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(FadioSpacing.s)
        .background(Color.fadioSurface, in: RoundedRectangle(cornerRadius: FadioRadius.control, style: .continuous))
        .fadioShadow()
        .accessibilityElement(children: .combine)
    }
}

/// Un record : genre, exercice (facultatif), date et valeur.
struct WorkoutRecordRow: View {
    let record: PersonalRecord
    var showsExercise = true

    var body: some View {
        HStack(spacing: FadioSpacing.s) {
            FadioIconBadge(systemName: "trophy.fill", color: .fadioAmber, size: 32)
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: showsExercise ? (record.exerciseName ?? WorkoutText.recordKind(record)) : WorkoutText.recordKind(record))
                    .font(.subheadline.weight(.semibold))
                HStack(spacing: FadioSpacing.xxs) {
                    if showsExercise {
                        Text(verbatim: WorkoutText.recordKind(record))
                    }
                    if let day = record.achievedDay {
                        Text(verbatim: WorkoutText.day(day))
                    }
                }
                .font(.caption)
                .foregroundStyle(Color.fadioInk2)
            }
            Spacer(minLength: FadioSpacing.xs)
            Text(verbatim: WorkoutText.record(record))
                .font(.body.weight(.bold).monospacedDigit())
        }
        .frame(minHeight: 44)
        .accessibilityElement(children: .combine)
    }
}

// MARK: Historique

private struct ExerciseHistoryTab: View {
    let model: ExerciseDetailModel

    var body: some View {
        VStack(alignment: .leading, spacing: FadioSpacing.s) {
            if model.history.isEmpty {
                FadioCard {
                    Label("workout.exercise.historyEmpty", systemImage: "clock")
                        .foregroundStyle(Color.fadioInk2)
                }
            }
            ForEach(Array(model.history.enumerated()), id: \.offset) { entry in
                let point = entry.element
                FadioCard {
                    HStack(alignment: .firstTextBaseline) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(verbatim: point.sessionName ?? String(localized: "workout.defaultName"))
                                .font(.headline)
                            if let day = point.day {
                                Text(verbatim: WorkoutText.day(day))
                                    .font(.caption)
                                    .foregroundStyle(Color.fadioInk2)
                            }
                        }
                        Spacer()
                        if model.record(forSession: point.sessionId) != nil {
                            Label("workout.exercise.recordBadge", systemImage: "trophy.fill")
                                .font(.caption.weight(.bold))
                                .foregroundStyle(Color.fadioAmberText)
                        }
                    }
                    let sets = (point.sets ?? []).sorted { ($0.setIndex ?? 0) < ($1.setIndex ?? 0) }
                    if sets.isEmpty {
                        Text(verbatim: WorkoutText.setLine(weightKg: point.bestWeightKg, reps: point.bestReps))
                            .font(.body.monospacedDigit())
                    } else {
                        ForEach(Array(sets.enumerated()), id: \.offset) { item in
                            HStack {
                                Group {
                                    if item.element.isWarmup == true {
                                        Text("workout.exercise.warmupSet")
                                    } else {
                                        Text("workout.exercise.setNumber \(item.offset + 1)")
                                    }
                                }
                                .font(.subheadline)
                                .foregroundStyle(Color.fadioInk2)
                                Spacer()
                                Text(verbatim: WorkoutText.setLine(weightKg: item.element.weightKg, reps: item.element.reps))
                                    .font(.subheadline.weight(.semibold).monospacedDigit())
                            }
                            .accessibilityElement(children: .combine)
                        }
                    }
                    if let e1rm = point.estimatedOneRepMaxKg {
                        Text("workout.exercise.e1rmLine \(Format.kg(e1rm))")
                            .font(.caption)
                            .foregroundStyle(Color.fadioVioletText)
                    }
                }
            }
        }
    }
}

// MARK: Réglages

private struct ExerciseSettingsTab: View {
    let model: ExerciseDetailModel

    @Environment(\.fadioContext) private var context
    @State private var nickname = ""
    @State private var unit: ExerciseUnit = .kg
    @State private var loaded = false
    @State private var saved = false
    @State private var adopted = false
    @State private var confirmAdopt = false

    var body: some View {
        VStack(alignment: .leading, spacing: FadioSpacing.m) {
            FadioCard {
                FadioSectionHeader("workout.exercise.settings.unit")
                Picker("workout.exercise.settings.unit", selection: $unit) {
                    Text("workout.exercise.unit.kg").tag(ExerciseUnit.kg)
                    Text("workout.exercise.unit.lb").tag(ExerciseUnit.lb)
                    Text("workout.exercise.unit.reps").tag(ExerciseUnit.reps)
                    Text("workout.exercise.unit.time").tag(ExerciseUnit.time)
                    Text("workout.exercise.unit.distance").tag(ExerciseUnit.distance)
                    Text("workout.exercise.unit.bodyweight").tag(ExerciseUnit.bodyweight)
                }
                .pickerStyle(.menu)
                .onChange(of: unit) { _, newValue in
                    guard loaded else { return }
                    Task { await save(try? Endpoints.setExerciseUnit(model.exerciseId, unit: newValue)) }
                }
            }
            FadioCard {
                FadioSectionHeader("workout.exercise.settings.nickname")
                TextField("workout.exercise.settings.nickname.placeholder", text: $nickname)
                    .textFieldStyle(.roundedBorder)
                    .submitLabel(.done)
                    .onSubmit { Task { await saveNickname() } }
                Button("workout.exercise.settings.save") { Task { await saveNickname() } }
                    .buttonStyle(.fadioSecondaryWide)
                if saved {
                    Label("workout.exercise.settings.saved", systemImage: "checkmark.circle.fill")
                        .font(.footnote)
                        .foregroundStyle(Color.fadioSuccessText)
                }
            }
            if model.exercise?.isCustom != true {
                FadioCard {
                    FadioSectionHeader("workout.exercise.settings.adopt")
                    Text("workout.exercise.settings.adopt.message")
                        .font(.subheadline)
                        .foregroundStyle(Color.fadioInk2)
                    Button("workout.exercise.settings.adopt.action") { confirmAdopt = true }
                        .buttonStyle(.fadioSecondaryWide)
                        .disabled(adopted)
                    if adopted {
                        Label("workout.exercise.settings.adopted", systemImage: "checkmark.circle.fill")
                            .font(.footnote)
                            .foregroundStyle(Color.fadioSuccessText)
                    }
                }
            }
        }
        .onAppear {
            guard !loaded else { return }
            nickname = model.exercise?.label ?? ""
            unit = model.exercise?.defaultUnitValue ?? .kg
            // Laisse passer le premier `onChange` dû au chargement.
            Task { @MainActor in loaded = true }
        }
        .confirmationDialog("workout.exercise.settings.adopt", isPresented: $confirmAdopt, titleVisibility: .visible) {
            Button("workout.exercise.settings.adopt.action") {
                let name = model.exercise?.displayName ?? ""
                Task {
                    await save(try? Endpoints.adoptExercise(model.exerciseId, name: name))
                    adopted = true
                }
            }
            Button("action.cancel", role: .cancel) {}
        }
    }

    private func saveNickname() async {
        let trimmed = nickname.trimmingCharacters(in: .whitespacesAndNewlines)
        await save(try? Endpoints.setExerciseLabel(model.exerciseId, label: trimmed))
        saved = true
    }

    private func save(_ request: APIRequest?) async {
        guard let request else { return }
        _ = try? await context.writer.enqueue(request, label: model.exercise?.displayName)
        Haptics.success()
    }
}
