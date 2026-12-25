import SwiftUI
import FadioFeatures

/// « Le fil » : la série à faire en grand, puis ce qui vient.
struct LiveFlowView: View {
    let engine: LiveWorkoutModel
    let state: LiveWorkoutState
    let bench: Bool
    let present: (LiveSheet) -> Void
    let end: () -> Void

    var body: some View {
        if let current = engine.current {
            if current.exercise.isCardio {
                CardioCard(engine: engine, exercise: current.exercise, lap: current.set)
                    .id(current.exercise.id)
            } else {
                CurrentSetCard(engine: engine, state: state, exercise: current.exercise, set: current.set, setIndex: current.setNumber - 1,
                               bench: bench, present: present)
                    .id(current.exercise.id)
            }
            if !bench { upcoming(current.exercise) }
        } else if state.exercises.isEmpty {
            message(.letsgo, "workout.empty.title", "workout.empty.message")
        } else {
            message(.celebrate, "workout.allDone.title", "workout.allDone.message")
        }
        if !bench {
            if state.exercises.isEmpty {
                Button("workout.addExercise") { present(.picker) }
                    .buttonStyle(.fadioPrimary)
                    .accessibilityIdentifier("workout.addExercise")
            } else {
                Button { present(.picker) } label: { Label("workout.addExercise", systemImage: "plus") }
                    .buttonStyle(LiveQuietCardStyle())
                    .accessibilityIdentifier("workout.addExercise")
            }
        }
    }

    private func message(_ pose: MascotPose, _ title: LocalizedStringKey, _ detail: LocalizedStringKey) -> some View {
        VStack(spacing: FadioSpacing.s) {
            MascotView(pose: pose, size: 132)
            Text(title)
                .font(.title2.weight(.heavy))
                .foregroundStyle(Color.fadioInk)
            Text(detail)
                .font(.body)
                .foregroundStyle(Color.fadioInk2)
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity)
        .padding(.vertical, FadioSpacing.xl)
        .accessibilityElement(children: .combine)
    }

    /// Les cinq prochaines séries, puis le cardio qui attend à la fin.
    @ViewBuilder
    private func upcoming(_ current: LiveExercise) -> some View {
        let next = state.upcomingSets(limit: 5)
        let shown = Set(next.map(\.exercise.id))
        let later = state.exercises.filter { $0.isCardio && !$0.isDone && $0.id != current.id && !shown.contains($0.id) }
        if !next.isEmpty || !later.isEmpty {
            VStack(alignment: .leading, spacing: FadioSpacing.xs) {
                Text("workout.flow.next")
                    .font(.headline.weight(.heavy))
                    .foregroundStyle(Color.fadioInk)
                    .padding(.horizontal, FadioSpacing.xxs)
                    .accessibilityAddTraits(.isHeader)
                ForEach(next) { item in
                    Button { select(item.exercise) } label: { row(item) }
                        .buttonStyle(.plain)
                        .accessibilityHint(Text("workout.round.select.hint"))
                }
                ForEach(later) { exercise in
                    LiveCard {
                        HStack(spacing: FadioSpacing.s) {
                            CardioBadge(size: 38)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(verbatim: exercise.name).font(.subheadline.weight(.heavy))
                                Text("workout.flow.last").font(.footnote).foregroundStyle(Color.fadioInk2)
                            }
                            Spacer(minLength: 0)
                            Button("workout.flow.go") { select(exercise) }
                                .buttonStyle(LiveLinkStyle())
                                .accessibilityLabel(Text(verbatim: String(localized: "workout.flow.go") + ", " + exercise.name))
                                .accessibilityIdentifier("workout.flow.go")
                        }
                    }
                }
            }
            .padding(.top, FadioSpacing.xs)
        }
    }

    private func row(_ item: LiveUpcomingSet) -> some View {
        LiveCard {
            HStack(spacing: FadioSpacing.s) {
                LiveExerciseThumb(exercise: item.exercise)
                VStack(alignment: .leading, spacing: 1) {
                    Text(verbatim: item.exercise.name)
                        .font(.subheadline.weight(.heavy))
                        .lineLimit(1)
                    Text(verbatim: WorkoutText.place(of: item.exercise, setIndex: item.setIndex, in: state))
                        .font(.footnote)
                        .foregroundStyle(Color.fadioInk2)
                        .lineLimit(1)
                }
                Spacer(minLength: FadioSpacing.xs)
                Text(verbatim: WorkoutText.plan(item.exercise, item.set))
                    .font(.subheadline.weight(.heavy).monospacedDigit())
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .layoutPriority(1)
            }
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    private func select(_ exercise: LiveExercise) {
        engine.select(exerciseID: exercise.id)
        Haptics.selection()
    }
}

/// Un bouton large et discret, posé comme une carte.
struct LiveQuietCardStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.subheadline.weight(.heavy))
            .foregroundStyle(Color.fadioVioletText)
            .frame(maxWidth: .infinity, minHeight: 52)
            .background(Color.fadioSurface, in: RoundedRectangle(cornerRadius: FadioRadius.card, style: .continuous))
            .fadioShadow()
            .opacity(configuration.isPressed ? 0.7 : 1)
            .contentShape(Rectangle())
    }
}

/// La série à faire : poids, répétitions, et tout le reste sous « Détails ».
private struct CurrentSetCard: View {
    let engine: LiveWorkoutModel
    let state: LiveWorkoutState
    let exercise: LiveExercise
    let set: LiveSet
    let setIndex: Int
    let bench: Bool
    let present: (LiveSheet) -> Void

    @State private var showsDetails = false
    @State private var showsWheel = false
    @ScaledMetric(relativeTo: .largeTitle) private var numberSize: CGFloat = 40
    @ScaledMetric(relativeTo: .largeTitle) private var benchSize: CGFloat = 68

    var body: some View {
        LiveCard(isCurrent: true) {
            header
            Group {
                if exercise.kind == .hold {
                    LiveDurationBox(title: "workout.cardio.duration", seconds: set.durationSec) { showsWheel = true }
                } else {
                    // Aux très grandes tailles de texte, les deux boîtes passent l'une sous l'autre.
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: FadioSpacing.xs) { boxes }
                            .frame(minWidth: bench ? 0 : numberSize * 5)
                        VStack(spacing: FadioSpacing.xs) { boxes }
                    }
                }
            }
            // Une nouvelle série repart d'un champ neuf : la saisie de l'ancienne ne déborde pas dessus.
            .id(set.id)
            Button(action: complete) {
                Text(verbatim: doneTitle)
                    .font(bench ? .title.weight(.heavy) : .headline.weight(.heavy))
                    .frame(maxWidth: .infinity, minHeight: bench ? 96 : 0)
            }
            .buttonStyle(.fadioPrimary)
            .accessibilityIdentifier("workout.round.done")
            .accessibilityHint(state.round?.following == nil ? Text("workout.done.hint") : Text("workout.round.noRest.hint"))
            if !bench {
                Button(showsDetails ? LocalizedStringKey("workout.details.hide") : LocalizedStringKey("workout.details.show")) {
                    withAnimation(FadioMotion.snappy) { showsDetails.toggle() }
                }
                .buttonStyle(LiveLinkStyle())
                .accessibilityIdentifier("workout.details")
                if showsDetails {
                    SetDetails(engine: engine, state: state, exercise: exercise, set: set, present: present)
                }
            }
        }
        .sheet(isPresented: $showsWheel) {
            DurationSheet(title: "workout.cardio.duration", initial: set.durationSec) { value in
                Task { await engine.edit(exerciseID: exercise.id, setID: set.id) { $0.durationSec = value } }
            }
        }
    }

    private var header: some View {
        HStack(spacing: FadioSpacing.s) {
            Button { present(.tool(.exercise, exerciseID: exercise.id)) } label: { LiveExerciseThumb(exercise: exercise, size: 52) }
                .buttonStyle(.plain)
                .accessibilityLabel(Text("workout.live.technique"))
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: exercise.name)
                    .font(bench ? .title.weight(.heavy) : .headline.weight(.heavy))
                    .fixedSize(horizontal: false, vertical: true)
                Text(verbatim: subtitle)
                    .font(.footnote.monospacedDigit())
                    .foregroundStyle(Color.fadioInk2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)
            Spacer(minLength: 0)
            if let letter = state.supersetLetter(of: exercise.id) { LetterChip(letter: letter, size: bench ? 44 : 28) }
        }
    }

    /// « Superset, tour 1 sur 3. Dernière fois : 22 kg × 9 ».
    private var subtitle: String {
        let place = WorkoutText.place(of: exercise, setIndex: setIndex, in: state)
        let type = set.setType == .normal ? "" : ", " + WorkoutText.setType(set.setType).lowercased()
        guard let previous = exercise.previous?.set(at: setIndex) else { return place + type }
        return place + type + ". " + String(localized: "workout.lastTime \(WorkoutText.previousSet(previous))")
    }

    private var doneTitle: String {
        if let following = state.round?.following { return String(localized: "workout.flow.doneThen \(following.letter)") }
        return String(localized: "workout.flow.done")
    }

    @ViewBuilder
    private var boxes: some View {
        LiveStepperBox(title: "workout.flow.weight", less: "workout.flow.weight.less", more: "workout.flow.weight.more", value: set.weightKg,
                       size: bench ? benchSize : numberSize,
                       step: { engine.adjustCurrentWeight(by: Double($0) * exercise.loadStepKg) },
                       commit: { value in edit { $0.weightKg = value } })
        LiveStepperBox(title: "workout.reps", less: "workout.flow.reps.less", more: "workout.flow.reps.more", value: set.reps.map(Double.init),
                       isWhole: true, size: bench ? benchSize : numberSize,
                       step: { engine.adjustCurrentReps(by: $0) },
                       commit: { value in edit { $0.reps = value.map { Int($0) } } })
    }

    private func edit(_ change: @escaping (inout LiveSet) -> Void) {
        Task { await engine.edit(exerciseID: exercise.id, setID: set.id, change) }
    }

    private func complete() {
        Task { await engine.complete(exerciseID: exercise.id, setID: set.id) }
    }
}

/// « Détails » : type de série, effort, note, dernière fois, et les outils.
private struct SetDetails: View {
    let engine: LiveWorkoutModel
    let state: LiveWorkoutState
    let exercise: LiveExercise
    let set: LiveSet
    let present: (LiveSheet) -> Void

    private static let types: [WorkoutSetType] = [.normal, .warmup, .drop, .failure]

    var body: some View {
        VStack(alignment: .leading, spacing: FadioSpacing.s) {
            if exercise.previous != nil || suggestion != nil {
                VStack(spacing: FadioSpacing.xs) {
                    if let suggestion {
                        Button {
                            engine.applyLoad(weightKg: suggestion.weightKg, reps: suggestion.reps, to: exercise.id)
                            Haptics.tap()
                        } label: {
                            Text("workout.live.suggestion \(WorkoutText.setLine(weightKg: suggestion.weightKg, reps: suggestion.reps))")
                        }
                        .buttonStyle(LiveQuietStyle())
                        .accessibilityHint(Text(Self.hint(suggestion.reason)))
                        if let trend = exercise.previous?.trend, suggestion.reason == .lighter || suggestion.reason == .comeBack {
                            LoadTrendText(trend: trend)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                    if exercise.previous != nil {
                        Button("workout.live.applyPrevious") {
                            engine.applyPreviousToRemaining(exerciseID: exercise.id)
                            Haptics.tap()
                        }
                        .buttonStyle(LiveQuietStyle())
                    }
                }
            }
            if exercise.kind == .strength { types }
            LiveLabeledField(title: "workout.flow.effort") {
                LiveNumberField(label: "workout.flow.effort", value: set.rpe, placeholder: String(localized: "workout.field.optional"), range: 0...10) { value in
                    Task { await engine.edit(exerciseID: exercise.id, setID: set.id) { $0.rpe = value } }
                }
            }
            .id(set.id)
            ExerciseNoteField(engine: engine, exercise: exercise)
            if let round = state.round, round.remaining.count > 1 {
                Button("workout.round.completeAll") { Task { await engine.completeCurrentRound() } }
                    .buttonStyle(LiveQuietStyle())
                    .accessibilityHint(Text("workout.round.completeAll.hint"))
                    .accessibilityIdentifier("workout.round.completeAll")
            }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 130), spacing: FadioSpacing.xs)], spacing: FadioSpacing.xs) {
                if exercise.kind == .strength {
                    tool("workout.plates.title", .plates)
                    tool("workout.warmup.title", .warmup)
                }
                tool("workout.live.swap", .swap)
                if state.exercises.count > 1 {
                    tool("workout.superset", .superset).accessibilityIdentifier("workout.tool.superset")
                }
                tool("workout.exercise.rest.short", .rest)
            }
        }
    }

    private var suggestion: LoadSuggestion? { engine.suggestion(for: exercise, increment: exercise.loadStepKg) }

    private static func hint(_ reason: LoadSuggestion.Reason) -> LocalizedStringKey {
        switch reason {
        case .topOfRange: return "workout.live.suggestion.heavier"
        case .addRep: return "workout.live.suggestion.addRep"
        case .repeatLast: return "workout.live.suggestion.repeat"
        case .lighter: return "workout.live.suggestion.lighter"
        case .comeBack: return "workout.live.suggestion.comeBack"
        }
    }

    private var types: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: FadioSpacing.xxs) { typeChips }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 130), spacing: FadioSpacing.xxs)], spacing: FadioSpacing.xxs) { typeChips }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Text("workout.set.type"))
    }

    @ViewBuilder
    private var typeChips: some View {
        // Un type venu d'ailleurs (« max de répétitions ») reste visible.
        ForEach(Self.types.contains(set.setType) ? Self.types : Self.types + [set.setType], id: \.self) { type in
            let isOn = set.setType == type
            Button {
                Task { await engine.edit(exerciseID: exercise.id, setID: set.id) { $0.setType = type } }
                Haptics.selection()
            } label: {
                Text(verbatim: WorkoutText.setTypeShort(type))
                    .font(.footnote.weight(.heavy))
                    .foregroundStyle(isOn ? Color.white : Color.fadioInk)
                    .lineLimit(1)
                    .fixedSize()
                    .padding(.horizontal, 10)
                    .frame(maxWidth: .infinity, minHeight: 40)
                    .background(isOn ? Color.fadioVioletFill : Color.fadioSurface2, in: Capsule())
                    .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(isOn ? .isSelected : [])
        }
    }

    private func tool(_ title: LocalizedStringKey, _ tool: LiveTool) -> some View {
        Button(title) { present(.tool(tool, exerciseID: exercise.id)) }
            .buttonStyle(LiveQuietStyle())
    }
}

/// La note d'un exercice, gardée quand on quitte le champ.
struct ExerciseNoteField: View {
    let engine: LiveWorkoutModel
    let exercise: LiveExercise

    @State private var text = ""
    @FocusState private var isFocused: Bool

    var body: some View {
        LiveLabeledField(title: "workout.flow.note") {
            TextField(text: $text, prompt: Text("workout.flow.note.placeholder"), axis: .vertical) { Text("workout.flow.note") }
                .font(.body)
                .lineLimit(2...5)
                .padding(.vertical, FadioSpacing.xs)
                .focused($isFocused)
        }
        .onAppear { text = exercise.notes ?? "" }
        .onChange(of: isFocused) { _, focused in if !focused { save() } }
        .onDisappear(perform: save)
    }

    private func save() {
        guard text != (exercise.notes ?? "") else { return }
        Task { await engine.saveNotes(text, for: exercise.id) }
    }
}
