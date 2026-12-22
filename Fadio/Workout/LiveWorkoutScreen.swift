import SwiftUI
import UIKit
import FadioFeatures

/// La séance en direct, en plein écran. Un seul geste par écran : la série à faire, puis le repos.
struct LiveWorkoutScreen: View {
    let start: WorkoutStart

    @Environment(AppModel.self) private var app
    @State private var center = WorkoutCenter.shared

    var body: some View {
        Group {
            if let engine = center.engine {
                LiveWorkoutContent(engine: engine, start: start)
            } else {
                LoadingStateView()
            }
        }
        .task {
            await center.configure(model: app)
            await center.engine?.start(start)
        }
        .onAppear { UIApplication.shared.isIdleTimerDisabled = true }
        .onDisappear { UIApplication.shared.isIdleTimerDisabled = false }
    }
}

private struct LiveWorkoutContent: View {
    let engine: LiveWorkoutModel
    let start: WorkoutStart

    @Environment(AppRouter.self) private var router
    @AppStorage("workoutBenchMode") private var benchMode = false
    @State private var showsList = false
    @State private var showsPicker = false
    @State private var confirmEnd = false
    @State private var isFinishing = false

    var body: some View {
        NavigationStack {
            Group {
                switch engine.phase {
                case .idle, .starting:
                    LoadingStateView()
                case .failed(let error):
                    ErrorStateView(message: error.userMessage) { await engine.start(start) }
                case .active, .finished:
                    if let state = engine.state {
                        active(state)
                    } else {
                        LoadingStateView()
                    }
                }
            }
            .background { LiveWorkoutBackground(bench: benchMode) }
            .toolbar { toolbar }
            .navigationBarTitleDisplayMode(.inline)
            .sheet(isPresented: $showsList) {
                LiveWorkoutListView(engine: engine)
                    .presentationDetents([.medium, .large])
            }
            .sheet(isPresented: $showsPicker) {
                ExercisePickerView { exercise in
                    Task { await engine.addExercise(exercise, afterCurrent: true) }
                }
            }
            .confirmationDialog("workout.end.title", isPresented: $confirmEnd, titleVisibility: .visible) {
                Button("workout.end.finish") { Task { await finish() } }
                Button(engine.abandonKeepsPlannedSession ? LocalizedStringKey("workout.end.abandon.keepPlan")
                                                         : LocalizedStringKey("workout.end.abandon"),
                       role: .destructive) {
                    Task {
                        await engine.abandon()
                        router.endWorkout()
                    }
                }
                Button("action.cancel", role: .cancel) {}
            } message: {
                Text("workout.end.message \(engine.state?.completedSets ?? 0)")
            }
        }
        // Seulement quand une série est validée (pas quand on annule une validation).
        .sensoryFeedback(.success, trigger: engine.state?.completedSets ?? 0) { old, new in new > old }
        .sensoryFeedback(.warning, trigger: engine.state?.rest != nil) { wasResting, isResting in wasResting && !isResting }
    }

    @ViewBuilder
    private func active(_ state: LiveWorkoutState) -> some View {
        VStack(spacing: 0) {
            if state.isPaused {
                Label("workout.paused", systemImage: "pause.circle.fill")
                    .font(.headline)
                    .padding(.vertical, 8)
                    .frame(maxWidth: .infinity)
                    .background(Color.fadioCoral.opacity(0.25))
            }
            if let rest = state.rest, !state.isPaused {
                RestView(engine: engine, rest: rest, bench: benchMode)
            } else if state.exercises.isEmpty {
                ContentUnavailableView {
                    VStack(spacing: FadioSpacing.s) {
                        MascotView(pose: .letsgo, size: 96)
                        Text("workout.empty.title")
                    }
                } description: {
                    Text("workout.empty.message")
                } actions: {
                    Button {
                        showsPicker = true
                    } label: {
                        Label("workout.addExercise", systemImage: "plus")
                    }
                    .buttonStyle(.fadioPrimary)
                    .frame(maxWidth: 320)
                }
            } else if !benchMode, let round = state.round {
                LiveRoundView(engine: engine, round: round)
            } else if let current = engine.current {
                CurrentSetView(engine: engine, exercise: current.exercise, set: current.set, setNumber: current.setNumber, bench: benchMode)
            } else {
                ContentUnavailableView {
                    Label {
                        Text("workout.allDone.title")
                    } icon: {
                        Image(systemName: "checkmark.seal.fill")
                            .foregroundStyle(Color.fadioSuccess)
                    }
                } description: {
                    Text("workout.allDone.message")
                } actions: {
                    VStack(spacing: FadioSpacing.s) {
                        Button {
                            Task { await finish() }
                        } label: {
                            Label("workout.end.finish", systemImage: "flag.checkered")
                        }
                        .buttonStyle(.fadioPrimary)
                        .disabled(isFinishing)
                        Button {
                            showsPicker = true
                        } label: {
                            Label("workout.addExercise", systemImage: "plus")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(LiveGlassButtonStyle())
                    }
                    .frame(maxWidth: 320)
                }
            }
            if !benchMode {
                Button {
                    showsList = true
                } label: {
                    Label {
                        Text("workout.showSession \(state.completedSets) \(state.totalSets)")
                            .monospacedDigit()
                    } icon: {
                        Image(systemName: "list.bullet")
                    }
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(LiveGlassButtonStyle())
                .padding(.horizontal)
                .padding(.bottom, FadioSpacing.s)
            }
        }
    }

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        ToolbarItem(placement: .topBarLeading) {
            Button {
                router.minimizeWorkout()
            } label: {
                Label("workout.minimize", systemImage: "chevron.down")
                    .frame(minWidth: 44, minHeight: 44)
            }
        }
        ToolbarItem(placement: .principal) {
            if let state = engine.state {
                SessionClock(state: state)
            }
        }
        ToolbarItemGroup(placement: .topBarTrailing) {
            Menu {
                if let state = engine.state {
                    Button {
                        Task { await engine.togglePause() }
                    } label: {
                        if state.isPaused {
                            Label("workout.resumeSession", systemImage: "play.fill")
                        } else {
                            Label("workout.pause", systemImage: "pause.fill")
                        }
                    }
                }
                Toggle(isOn: $benchMode) {
                    Label("workout.benchMode", systemImage: "eye")
                }
                Button {
                    showsPicker = true
                } label: {
                    Label("workout.addExercise", systemImage: "plus")
                }
            } label: {
                Label("workout.more", systemImage: "ellipsis.circle")
                    .frame(minWidth: 44, minHeight: 44)
            }
            if engine.state == nil {
                Button("workout.close") { router.endWorkout() }
            } else {
                Button("workout.end") { confirmEnd = true }
                    .fontWeight(.semibold)
                    .disabled(isFinishing)
            }
        }
    }

    private func finish() async {
        guard !isFinishing else { return }
        isFinishing = true
        defer { isFinishing = false }
        guard let id = await engine.finish() else { return }
        router.endWorkout()
        // Laisse le plein écran se fermer avant d'ouvrir le bilan.
        try? await Task.sleep(for: .milliseconds(500))
        router.present(.workout(.summary(sessionId: id)))
    }
}

/// Nom de la séance et chronomètre (pauses déduites).
private struct SessionClock: View {
    let state: LiveWorkoutState

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            let elapsed = state.elapsed(at: context.date)
            VStack(spacing: 0) {
                Text(verbatim: state.name ?? String(localized: "workout.defaultName"))
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
                Text(verbatim: WorkoutText.clock(elapsed))
                    .font(.caption.weight(.semibold).monospacedDigit())
                    .foregroundStyle(Color.fadioCoralText)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text(verbatim: state.name ?? String(localized: "workout.defaultName")))
            .accessibilityValue(Text("workout.elapsed \(WorkoutText.duration(elapsed))"))
        }
    }
}

/// La série à faire : très gros chiffres, réglages ±, et « Fait » sur la moitié basse.
private struct CurrentSetView: View {
    let engine: LiveWorkoutModel
    let exercise: LiveExercise
    let set: LiveSet
    let setNumber: Int
    let bench: Bool

    @ScaledMetric(relativeTo: .largeTitle) private var bigSize: CGFloat = 64
    @ScaledMetric(relativeTo: .body) private var thumbSize: CGFloat = 64
    @State private var editing: LiveEditedValue?
    @State private var tool: LiveTool?
    @State private var center = WorkoutCenter.shared

    var body: some View {
        VStack(spacing: FadioSpacing.m) {
            if !bench, let state = engine.state, state.exercises.count > 1 {
                ExerciseProgressDots(state: state)
                    .padding(.horizontal)
            }
            if !bench {
                VStack(spacing: FadioSpacing.xxs) {
                    HStack(alignment: .center, spacing: 12) {
                        Button {
                            tool = .exercise
                        } label: {
                            ExerciseGIFView(exercise: catalogExercise, cornerRadius: FadioRadius.control)
                                .frame(width: thumbSize, height: thumbSize)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(Text("workout.live.technique"))
                        VStack(alignment: .leading, spacing: 2) {
                            Text(verbatim: exercise.name)
                                .font(.title2.weight(.bold))
                                .multilineTextAlignment(.leading)
                            Text("workout.setOf \(setNumber) \(exercise.sets.count)")
                                .font(.headline.monospacedDigit())
                                .foregroundStyle(Color.fadioCoralText)
                        }
                        Spacer(minLength: 0)
                    }
                    HStack {
                        if let target = exercise.target.flatMap({ WorkoutText.target($0.setTarget) }) {
                            Text("workout.goal \(target)")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                    }
                }
                .padding(.horizontal)
            }

            // Au banc, un superset change d'exercice à chaque série : son nom reste visible.
            if bench, let letter = engine.state?.supersetLetter(of: exercise.id) {
                HStack(spacing: FadioSpacing.s) {
                    RoundLetterBadge(letter: letter, progress: .current, size: 44)
                    Text(verbatim: exercise.name)
                        .font(.title.weight(.heavy))
                        .lineLimit(2)
                        .minimumScaleFactor(0.7)
                    Spacer(minLength: 0)
                }
                .padding(.horizontal)
            }

            Spacer(minLength: 0)

            ViewThatFits(in: .horizontal) {
                HStack(alignment: .top, spacing: FadioSpacing.s) { weightControl; repsControl }
                VStack(spacing: FadioSpacing.s) { weightControl; repsControl }
            }
            .padding(.horizontal)

            if !bench, let previous = exercise.previous, previous.weightKg != nil || previous.reps != nil {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 8) { previousLine(previous); helpers }
                    VStack(spacing: 8) { previousLine(previous); helpers }
                }
                .padding(.horizontal)
            }

            if !bench {
                RPEPicker(value: set.rpe) { engine.setCurrentRPE($0) }
                    .padding(.horizontal)
                LiveToolsRow(tool: $tool)
                    .padding(.horizontal)
            }

            Spacer(minLength: 0)

            Button {
                Task { await engine.completeCurrentSet() }
            } label: {
                Label("workout.done", systemImage: "checkmark")
                    .font(.title.weight(.heavy))
                    .frame(maxWidth: .infinity, minHeight: bench ? 160 : 84)
            }
            .buttonStyle(.fadioPrimary)
            .shadow(color: Color.fadioCoral.opacity(0.35), radius: 16, y: 10)
            .padding(.horizontal)
            .accessibilityHint(Text("workout.done.hint"))
        }
        .padding(.vertical)
        .sheet(item: $editing) { value in
            LiveValueSheet(engine: engine, exerciseID: exercise.id, set: set, value: value)
        }
        .sheet(item: $tool) { value in
            LiveToolSheet(tool: value, engine: engine, exercise: exercise, weightKg: set.weightKg, catalogExercise: catalogExercise)
        }
    }

    /// L'exercice du catalogue (muscles, GIF), s'il est connu.
    private var catalogExercise: Exercise? {
        center.catalog?.exercise(id: exercise.exerciseId) ?? Exercise(id: exercise.exerciseId, name: exercise.name)
    }

    private func previousLine(_ previous: LivePrevious) -> some View {
        Text("workout.lastTime \(WorkoutText.setLine(weightKg: previous.weightKg, reps: previous.reps))")
            .font(.subheadline)
            .foregroundStyle(.secondary)
    }

    /// « Appliquer la perf précédente » et la charge suggérée.
    @ViewBuilder
    private var helpers: some View {
        Button {
            engine.applyPreviousToRemaining(exerciseID: exercise.id)
            Haptics.tap()
        } label: {
            Label("workout.live.applyPrevious", systemImage: "arrow.uturn.backward")
        }
        .buttonStyle(LiveGlassButtonStyle())
        if let suggestion = engine.suggestion(for: exercise) {
            Button {
                engine.applyLoad(weightKg: suggestion.weightKg, reps: suggestion.reps, to: exercise.id)
                Haptics.tap()
            } label: {
                Label {
                    Text("workout.live.suggestion \(WorkoutText.setLine(weightKg: suggestion.weightKg, reps: suggestion.reps))")
                } icon: {
                    Image(systemName: "sparkles")
                }
            }
            .buttonStyle(LiveGlassButtonStyle(tint: .fadioViolet))
            .accessibilityHint(Text(Self.suggestionHint(suggestion.reason)))
        }
    }

    private static func suggestionHint(_ reason: LoadSuggestion.Reason) -> LocalizedStringKey {
        switch reason {
        case .topOfRange: return "workout.live.suggestion.heavier"
        case .addRep: return "workout.live.suggestion.addRep"
        case .repeatLast: return "workout.live.suggestion.repeat"
        }
    }

    private var numberSize: CGFloat { bench ? bigSize * 1.5 : bigSize }

    private var weightControl: some View {
        ValueControl(
            title: "workout.weight",
            value: set.weightKg.map(Format.kg) ?? "—",
            size: numberSize,
            decrement: { engine.adjustCurrentWeight(by: -2.5) },
            increment: { engine.adjustCurrentWeight(by: 2.5) },
            edit: { editing = .weight })
    }

    private var repsControl: some View {
        ValueControl(
            title: "workout.reps",
            value: set.reps.map { String($0) } ?? "—",
            size: numberSize,
            decrement: { engine.adjustCurrentReps(by: -1) },
            increment: { engine.adjustCurrentReps(by: 1) },
            edit: { editing = .reps })
    }
}

/// Une grosse valeur avec − et +, réglable au VoiceOver par balayage vertical.
struct ValueControl: View {
    let title: LocalizedStringKey
    let value: String
    let size: CGFloat
    let decrement: () -> Void
    let increment: () -> Void
    let edit: () -> Void

    var body: some View {
        VStack(spacing: FadioSpacing.xs) {
            Text(title)
                .font(.caption.weight(.heavy))
                .foregroundStyle(.secondary)
                .textCase(.uppercase)
            Button(action: edit) {
                Text(verbatim: value)
                    .font(.system(size: size, weight: .heavy, design: .rounded))
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.4)
                    .foregroundStyle(.primary)
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.plain)
            HStack(spacing: FadioSpacing.s) {
                stepButton("minus", action: decrement)
                Spacer(minLength: 0)
                stepButton("plus", action: increment)
            }
        }
        .padding(FadioSpacing.s)
        .frame(maxWidth: .infinity)
        .background(LivePalette.panel, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(title))
        .accessibilityValue(Text(verbatim: value))
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: increment()
            case .decrement: decrement()
            @unknown default: break
            }
        }
        .accessibilityAction(named: Text("workout.editValue")) { edit() }
    }

    private func stepButton(_ symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.title2.weight(.bold))
                .foregroundStyle(Color.fadioInk)
                .frame(width: 56, height: 52)
                .background(LivePalette.control, in: Capsule())
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .buttonRepeatBehavior(.enabled)
    }
}

/// La valeur touchée pour être saisie au clavier.
enum LiveEditedValue: String, Identifiable {
    case weight, reps
    var id: String { rawValue }
}

/// La saisie au clavier du poids ou des répétitions d'une série de la séance.
struct LiveValueSheet: View {
    let engine: LiveWorkoutModel
    let exerciseID: String
    let set: LiveSet
    let value: LiveEditedValue

    var body: some View {
        ValueEditor(kind: value == .weight ? .weight : .reps,
                    initial: value == .weight ? set.weightKg : set.reps.map(Double.init)) { newValue in
            Task {
                if value == .weight {
                    await engine.update(exerciseID: exerciseID, setID: set.id, weightKg: .some(newValue))
                } else {
                    await engine.update(exerciseID: exerciseID, setID: set.id, reps: .some(newValue.map { Int($0) }))
                }
            }
        }
        .presentationDetents([.height(260)])
    }
}

/// Saisie au clavier d'un poids ou d'un nombre de répétitions.
struct ValueEditor: View {
    enum Kind { case weight, reps }

    let kind: Kind
    let initial: Double?
    let save: (Double?) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @FocusState private var focused: Bool

    var body: some View {
        NavigationStack {
            Form {
                TextField(kind == .weight ? LocalizedStringKey("workout.weight.placeholder") : LocalizedStringKey("workout.reps.placeholder"), text: $text)
                    .keyboardType(kind == .weight ? .decimalPad : .numberPad)
                    .font(.title.monospacedDigit())
                    .focused($focused)
                    .listRowBackground(Color.fadioSurface)
            }
            .fadioGroupedBackground()
            .tint(Color.fadioViolet)
            .navigationTitle(kind == .weight ? LocalizedStringKey("workout.weight") : LocalizedStringKey("workout.reps"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("action.cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("action.done") {
                        save(parsed)
                        dismiss()
                    }
                }
            }
            .onAppear {
                if let initial {
                    text = kind == .weight ? initial.formatted(.number.precision(.fractionLength(0...2))) : String(Int(initial))
                }
                focused = true
            }
        }
    }

    /// Accepte la virgule comme le point.
    private var parsed: Double? {
        let normalized = text.replacingOccurrences(of: ",", with: ".").trimmingCharacters(in: .whitespaces)
        guard let value = Double(normalized), value >= 0 else { return nil }
        return kind == .reps ? value.rounded() : value
    }
}

/// Le repos : l'écran entier, compte à rebours, −15 s / +30 s / Passer, et la suite.
private struct RestView: View {
    let engine: LiveWorkoutModel
    let rest: RestTimer
    let bench: Bool

    @ScaledMetric(relativeTo: .largeTitle) private var clockSize: CGFloat = 72
    @ScaledMetric(relativeTo: .largeTitle) private var ringSize: CGFloat = 240

    /// Plus petit dans un superset : les lignes du prochain tour doivent tenir dessous, même sur un petit iPhone.
    private var ringDiameter: CGFloat {
        let scale: CGFloat = bench ? 1.2 : engine.state?.round == nil ? 1 : 0.75
        return min(ringSize * scale, bench ? 340 : 300)
    }

    var body: some View {
        VStack(spacing: FadioSpacing.xl) {
            Spacer(minLength: 0)
            Text("workout.rest")
                .font(.title3.weight(.semibold))
                .foregroundStyle(.secondary)
            // Le grand anneau du repos (se vide jusqu'à la fin), le compte à rebours au centre.
            ZStack {
                TimelineView(.periodic(from: .now, by: 1)) { context in
                    RestRing(rest: rest, now: context.date)
                }
                .accessibilityHidden(true)
                Text(timerInterval: Date.now...max(Date.now, rest.endsAt), countsDown: true)
                    .font(.system(size: bench ? clockSize * 1.4 : clockSize, weight: .heavy, design: .rounded))
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.4)
                    .padding(.horizontal, FadioSpacing.xl)
                    .accessibilityLabel(Text("workout.rest.remaining"))
            }
            .frame(width: ringDiameter, height: ringDiameter)

            ViewThatFits(in: .horizontal) {
                HStack(spacing: FadioSpacing.xs) { buttons }
                VStack(spacing: FadioSpacing.xs) { buttons }
            }
            .padding(.horizontal)

            if !bench, let round = engine.state?.round {
                NextRoundCard(round: round)
            } else if !bench, let next = engine.current {
                VStack(spacing: FadioSpacing.xxs) {
                    Text("workout.next \(next.exercise.name) \(WorkoutText.setLine(next.set))")
                        .font(.headline.monospacedDigit())
                        .multilineTextAlignment(.center)
                }
                .padding(FadioSpacing.m)
                .frame(maxWidth: .infinity)
                .background(LivePalette.panel, in: RoundedRectangle(cornerRadius: FadioRadius.card, style: .continuous))
                .padding(.horizontal)
            }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity)
        .task(id: rest.endsAt) {
            let remaining = rest.endsAt.timeIntervalSinceNow
            if remaining > 0 { try? await Task.sleep(for: .seconds(remaining)) }
            guard !Task.isCancelled else { return }
            engine.clearRestIfOver()
        }
    }

    @ViewBuilder
    private var buttons: some View {
        Button { engine.addRest(-15) } label: {
            Text("workout.rest.minus15").frame(maxWidth: .infinity)
        }
        .buttonStyle(LiveGlassButtonStyle(height: 52))
        Button { engine.addRest(30) } label: {
            Text("workout.rest.plus30").frame(maxWidth: .infinity)
        }
        .buttonStyle(LiveGlassButtonStyle(height: 52))
        Button { engine.skipRest() } label: {
            Text("workout.rest.skip").frame(maxWidth: .infinity)
        }
        .accessibilityIdentifier("workout.rest.skip")
        .buttonStyle(LiveGlassButtonStyle(height: 52, filled: true))
    }
}

// MARK: Mode séance (refonte, lot 3)

/// Les surfaces du mode séance, dans le thème de l'app : voile clair sur fond sombre, blanc sur fond lavande.
enum LivePalette {
    static let panel = adaptive(dark: UIColor.white.withAlphaComponent(0.08), light: .white)
    static let control = adaptive(dark: UIColor.white.withAlphaComponent(0.14), light: UIColor(named: "Violet")?.withAlphaComponent(0.12) ?? .systemGray5)
    static let track = adaptive(dark: UIColor.white.withAlphaComponent(0.14), light: UIColor.black.withAlphaComponent(0.10))
    /// Au banc : le contraste maximal, noir la nuit, blanc le jour.
    static let bench = adaptive(dark: .black, light: .white)

    private static func adaptive(dark: UIColor, light: UIColor) -> Color {
        Color(uiColor: UIColor { $0.userInterfaceStyle == .dark ? dark : light })
    }
}

/// Le fond du mode séance : celui de l'app avec deux halos violet et corail ; uni au banc.
private struct LiveWorkoutBackground: View {
    let bench: Bool
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        if bench {
            LivePalette.bench.ignoresSafeArea()
        } else {
            let strength = colorScheme == .dark ? 1 : 0.4
            ZStack {
                Color.fadioBackground
                RadialGradient(colors: [Color.fadioViolet.opacity(0.45 * strength), .clear], center: .topLeading, startRadius: 0, endRadius: 420)
                RadialGradient(colors: [Color.fadioCoral.opacity(0.28 * strength), .clear], center: .bottomTrailing, startRadius: 0, endRadius: 380)
            }
            .ignoresSafeArea()
        }
    }
}

/// L'effort ressenti de la série (RPE 6 à 10) ; un second appui l'efface.
struct RPEPicker: View {
    let value: Double?
    let select: (Double?) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("workout.live.rpe")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
            HStack(spacing: 6) {
                ForEach(RPEScale.values, id: \.self) { rpe in
                    let selected = value.map { Int($0.rounded()) } == rpe
                    Button {
                        select(selected ? nil : Double(rpe))
                        Haptics.selection()
                    } label: {
                        Text(verbatim: String(rpe))
                            .font(.headline.monospacedDigit())
                            .frame(maxWidth: .infinity, minHeight: 44)
                            .foregroundStyle(selected ? Color.white : Color.primary)
                            .background(selected ? Color.fadioViolet : LivePalette.panel,
                                        in: RoundedRectangle(cornerRadius: FadioRadius.control, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(Text("workout.live.rpe.a11y \(rpe) \(RPEScale.repsInReserve(rpe))"))
                    .accessibilityAddTraits(selected ? .isSelected : [])
                }
            }
        }
    }
}

/// Les outils de la série : disques, échauffement, remplacer, superset (deux exercices ou plus).
enum LiveTool: String, Identifiable {
    case plates, warmup, swap, exercise, superset
    var id: String { rawValue }
}

struct LiveToolsRow: View {
    @Binding var tool: LiveTool?

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 8) { buttons }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 140), spacing: 8)], spacing: 8) { buttons }
        }
    }

    @ViewBuilder
    private var buttons: some View {
        toolButton("workout.plates.title", symbol: "circle.grid.2x1") { tool = .plates }
        toolButton("workout.warmup.title", symbol: "flame") { tool = .warmup }
        toolButton("workout.live.swap", symbol: "arrow.left.arrow.right") { tool = .swap }
        toolButton("workout.superset", symbol: "link") { tool = .superset }
            .accessibilityIdentifier("workout.tool.superset")
    }

    private func toolButton(_ title: LocalizedStringKey, symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: symbol)
                .labelStyle(.titleAndIcon)
                .frame(maxWidth: .infinity)
        }
        .buttonStyle(LiveGlassButtonStyle(font: .caption.weight(.bold)))
    }
}

/// La feuille d'un outil, ouverte au-dessus de la séance.
struct LiveToolSheet: View {
    let tool: LiveTool
    let engine: LiveWorkoutModel
    let exercise: LiveExercise
    let weightKg: Double?
    let catalogExercise: Exercise?

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        switch tool {
        case .swap:
            ExerciseSwapView(engine: engine, exercise: exercise)
        case .superset:
            SupersetPicker(engine: engine, exerciseID: exercise.id)
        case .plates, .warmup, .exercise:
            NavigationStack {
                content
                    .navigationDestination(for: WorkoutSheet.self) { WorkoutRouteView(route: $0) }
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) {
                            Button("action.done") { dismiss() }
                        }
                    }
            }
        }
    }

    @ViewBuilder
    private var content: some View {
        switch tool {
        case .plates:
            PlateCalculatorView(initialWeightKg: weightKg)
        case .warmup:
            WarmupView(initialWeightKg: weightKg)
        case .exercise, .swap, .superset:
            ExerciseDetailView(exerciseId: exercise.exerciseId, name: exercise.name)
        }
    }
}

/// L'anneau du repos : la part qui reste, calculée à chaque seconde.
private struct RestRing: View {
    let rest: RestTimer
    let now: Date

    var body: some View {
        let total = max(1, rest.endsAt.timeIntervalSince(rest.startedAt))
        let left = max(0, rest.endsAt.timeIntervalSince(now))
        let progress = min(max(left / total, 0), 1)
        ZStack {
            Circle()
                .stroke(LivePalette.track, lineWidth: 12)
            Circle()
                .trim(from: 0, to: progress)
                .stroke(LinearGradient.fadio, style: StrokeStyle(lineWidth: 12, lineCap: .round))
                .rotationEffect(.degrees(-90))
        }
        .padding(6)
    }
}

/// Bouton du mode séance : capsule légère sur le fond (ou pleine, pour « Passer »).
struct LiveGlassButtonStyle: ButtonStyle {
    var tint: Color?
    var height: CGFloat = 44
    var filled = false
    var font: Font = .subheadline.weight(.bold)

    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(font)
            .foregroundStyle(filled ? Color.fadioBackground : Color.fadioInk)
            .padding(.horizontal, FadioSpacing.m)
            .frame(minHeight: height)
            .background(background(pressed: configuration.isPressed), in: Capsule())
            .opacity(isEnabled ? 1 : 0.45)
            .contentShape(Capsule())
    }

    private func background(pressed: Bool) -> Color {
        if filled { return Color.fadioInk.opacity(pressed ? 0.8 : 1) }
        guard let tint else { return pressed ? LivePalette.track : LivePalette.control }
        return tint.opacity(pressed ? 0.4 : 0.25)
    }
}

/// L'avancement de la séance : un trait par exercice, corail quand il est fini.
struct ExerciseProgressDots: View {
    let state: LiveWorkoutState

    var body: some View {
        let current = state.position?.exerciseIndex
        let doneCount = state.exercises.filter { exercise in !exercise.sets.isEmpty && exercise.sets.allSatisfy { $0.completed } }.count
        HStack(spacing: 6) {
            ForEach(Array(state.exercises.enumerated()), id: \.element.id) { item in
                Capsule()
                    .fill(Self.fill(done: !item.element.sets.isEmpty && item.element.sets.allSatisfy { $0.completed },
                                    isCurrent: item.offset == current))
                    .frame(height: 5)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("workout.live.exerciseProgress \(doneCount) \(state.exercises.count)"))
    }

    private static func fill(done: Bool, isCurrent: Bool) -> Color {
        if done { return .fadioCoral }
        if isCurrent { return Color.fadioCoral.opacity(0.55) }
        return LivePalette.track
    }
}
