import SwiftUI
import FadioFeatures

// Les outils de la séance : menu d'un exercice, disques, échauffement, remplacement, supersets et repos.

/// Les outils d'un exercice.
enum LiveTool: String, Identifiable {
    case plates, warmup, swap, exercise, superset, rest
    var id: String { rawValue }
}

/// Une feuille ouverte au-dessus de la séance.
enum LiveSheet: Identifiable {
    case picker
    case info
    case muscles
    case tool(LiveTool, exerciseID: String)

    var id: String {
        switch self {
        case .picker: return "picker"
        case .info: return "info"
        case .muscles: return "muscles"
        case .tool(let tool, let exerciseID): return tool.rawValue + "/" + exerciseID
        }
    }
}

/// La feuille d'un outil.
struct LiveToolSheet: View {
    let tool: LiveTool
    let engine: LiveWorkoutModel
    let exercise: LiveExercise

    @Environment(\.dismiss) private var dismiss

    private var weightKg: Double? {
        exercise.firstIncompleteIndex.flatMap { exercise.sets[$0].weightKg } ?? exercise.sets.compactMap(\.weightKg).max()
    }

    var body: some View {
        switch tool {
        case .swap:
            ExerciseSwapView(engine: engine, exercise: exercise)
        case .superset:
            SupersetPicker(engine: engine, exerciseID: exercise.id)
        case .rest:
            RestPicker(engine: engine, exercise: exercise)
                .presentationDetents([.medium])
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
            WarmupView(initialWeightKg: weightKg) { steps in
                engine.addWarmup(steps, to: exercise.id)
                Haptics.success()
                dismiss()
            }
        case .exercise, .swap, .superset, .rest:
            ExerciseDetailView(exerciseId: exercise.exerciseId, name: exercise.name)
        }
    }
}

/// Le menu « ⋯ » d'un exercice de la feuille.
struct LiveExerciseMenu: View {
    let engine: LiveWorkoutModel
    let exercise: LiveExercise
    let state: LiveWorkoutState
    let present: (LiveSheet) -> Void

    var body: some View {
        Menu {
            Button { engine.select(exerciseID: exercise.id) } label: { Label("workout.exercise.doNow", systemImage: "play") }
                .disabled(exercise.isDone)
            if let index = state.index(ofExercise: exercise.id) {
                if index > 0 {
                    Button { move(index, to: index - 1) } label: { Label("workout.exercise.moveUp", systemImage: "arrow.up") }
                }
                if index + 1 < state.exercises.count {
                    Button { move(index, to: index + 2) } label: { Label("workout.exercise.moveDown", systemImage: "arrow.down") }
                }
            }
            Divider()
            Button { open(.exercise) } label: { Label("workout.live.technique", systemImage: "info.circle") }
            Button { open(.swap) } label: { Label("workout.live.swap", systemImage: "arrow.left.arrow.right") }
            if exercise.kind == .strength {
                Button { open(.warmup) } label: { Label("workout.warmup.title", systemImage: "flame") }
                Button { open(.plates) } label: { Label("workout.plates.title", systemImage: "circle.grid.2x1") }
            }
            if state.exercises.count > 1 {
                Button { open(.superset) } label: {
                    if state.isInSuperset(exercise.id) {
                        Label("workout.superset.edit", systemImage: "link")
                    } else {
                        Label("workout.superset.create", systemImage: "link")
                    }
                }
            }
            if state.isInSuperset(exercise.id) {
                Button { Task { await engine.removeFromSuperset(exercise.id) } } label: {
                    Label("workout.exercise.unlink", systemImage: "personalhotspot.slash")
                }
            }
            if !exercise.exerciseId.isEmpty {
                ExerciseKindPicker(kind: exercise.kind, category: exercise.info?.category) {
                    WorkoutCenter.shared.setKind($0, exerciseId: exercise.exerciseId)
                }
                .pickerStyle(.menu)
            }
            if !exercise.isCardio {
                Button { open(.rest) } label: { Label("workout.exercise.rest", systemImage: "timer") }
            }
            Divider()
            Button(role: .destructive) { Task { await engine.removeExercise(exercise.id) } } label: {
                Label("workout.exercise.remove", systemImage: "trash")
            }
        } label: {
            Image(systemName: "ellipsis")
                .font(.body.weight(.heavy))
                .foregroundStyle(Color.fadioInk2)
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .accessibilityLabel(Text("workout.exercise.actions \(exercise.name)"))
    }

    private func open(_ tool: LiveTool) { present(.tool(tool, exerciseID: exercise.id)) }

    private func move(_ index: Int, to destination: Int) {
        Task { await engine.moveExercises(from: IndexSet(integer: index), to: destination) }
    }
}

/// Ce qu'on saisit pour un exercice : poids et répétitions, durée, ou cardio.
struct ExerciseKindPicker: View {
    let kind: LiveExerciseKind
    let category: String?
    let choose: (LiveExerciseKind) -> Void

    var body: some View {
        Picker(selection: Binding(get: { kind }, set: { if $0 != kind { choose($0) } })) {
            Label("workout.kind.strength", systemImage: "dumbbell").tag(LiveExerciseKind.strength)
            // Une course ou un sport a déjà sa durée dans « Cardio ».
            if category != "cardio", category != "sport" {
                Label("workout.kind.hold", systemImage: "timer").tag(LiveExerciseKind.hold)
            }
            Label("workout.kind.cardio", systemImage: "figure.run").tag(LiveExerciseKind.cardio)
        } label: {
            Label("workout.kind.title", systemImage: "slider.horizontal.3")
        }
    }
}

/// La pastille « A », « B », « C » d'un exercice du tour ; cochée en vert quand sa série est faite.
struct RoundLetterBadge: View {
    let letter: String
    let progress: LiveRound.Progress
    var size: CGFloat = 32

    var body: some View {
        ZStack {
            Circle().fill(fill)
            if progress == .done {
                Image(systemName: "checkmark")
                    .font(.system(size: size * 0.45, weight: .heavy))
                    .foregroundStyle(Color.white)
            } else {
                Text(verbatim: letter)
                    .font(.system(size: size * 0.5, weight: .heavy, design: .rounded))
                    .foregroundStyle(progress == .current ? Color.white : Color.fadioInk2)
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }

    private var fill: Color {
        switch progress {
        case .done: return .fadioSuccess
        case .current: return .fadioViolet
        case .upcoming: return .fadioTrack
        }
    }
}

/// Créer ou modifier un superset d'un coup : cocher deux exercices, trois ou plus, et régler le repos du tour.
struct SupersetPicker: View {
    let engine: LiveWorkoutModel
    let exerciseID: String

    @Environment(\.dismiss) private var dismiss
    @State private var selected: Set<String> = []
    @State private var rest: Double = 90
    @State private var isSaving = false

    static let restChoices: [Double] = [0, 30, 45, 60, 75, 90, 120, 150, 180, 240, 300]

    private var exercises: [LiveExercise] { engine.state?.exercises ?? [] }
    /// Les cochés, dans l'ordre de la séance.
    private var members: [String] { exercises.map(\.id).filter { selected.contains($0) } }
    private var isEditing: Bool { engine.state?.isInSuperset(exerciseID) == true }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(exercises) { exercise in
                        Button {
                            if selected.contains(exercise.id) {
                                selected.remove(exercise.id)
                            } else {
                                selected.insert(exercise.id)
                            }
                            Haptics.selection()
                        } label: {
                            row(exercise)
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(selected.contains(exercise.id) ? .isSelected : [])
                    }
                    .listRowBackground(Color.fadioSurface)
                } footer: {
                    Text("workout.superset.picker.message")
                }
                Section {
                    Picker("workout.superset.picker.rest", selection: $rest) {
                        ForEach(choices, id: \.self) { value in
                            Text(verbatim: value == 0 ? String(localized: "workout.rest.none") : WorkoutText.clock(value)).tag(value)
                        }
                    }
                    .listRowBackground(Color.fadioSurface)
                }
                Section {
                    Button {
                        save(members)
                    } label: {
                        Text(verbatim: saveTitle)
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.fadioPrimary)
                    .disabled(members.count < 2 || isSaving)
                    if isEditing {
                        Button("workout.superset.picker.dissolve", role: .destructive) { save([]) }
                            .frame(maxWidth: .infinity, minHeight: 44)
                            .disabled(isSaving)
                    }
                }
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)
                .listRowInsets(EdgeInsets(top: FadioSpacing.xxs, leading: 0, bottom: FadioSpacing.xxs, trailing: 0))
            }
            .workoutListBackground()
            .tint(Color.fadioViolet)
            .navigationTitle("workout.superset.picker.title")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("action.cancel") { dismiss() } }
            }
            .onAppear(perform: prefill)
        }
    }

    private func row(_ exercise: LiveExercise) -> some View {
        let isOn = selected.contains(exercise.id)
        let letter = members.firstIndex(of: exercise.id).map { LiveRound.letter($0) }
        return HStack(spacing: FadioSpacing.s) {
            RoundLetterBadge(letter: letter ?? "", progress: isOn ? .current : .upcoming)
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: exercise.name)
                    .font(.headline)
                    .foregroundStyle(Color.fadioInk)
                Text("workout.list.setsDone \(exercise.completedSets) \(exercise.sets.count)")
                    .font(.caption.weight(.semibold).monospacedDigit())
                    .foregroundStyle(Color.fadioInk2)
            }
            Spacer(minLength: 0)
        }
        .frame(minHeight: 48)
        .contentShape(Rectangle())
    }

    private var saveTitle: String {
        members.count < 2 ? String(localized: "workout.superset.picker.pick")
                          : String(localized: "workout.superset.picker.save \(WorkoutText.groupName(memberCount: members.count))")
    }

    /// Un repos de programme hors de la liste (ex. 100 s) reste proposé tel quel.
    private var choices: [Double] {
        Self.restChoices.contains(rest) ? Self.restChoices : (Self.restChoices + [rest]).sorted()
    }

    /// Le groupe actuel ; sinon l'exercice et celui qui le suit.
    private func prefill() {
        guard selected.isEmpty, let state = engine.state, let index = state.index(ofExercise: exerciseID) else { return }
        rest = engine.restSec(after: exerciseID)
        let group = state.supersetMembers(of: index)
        if group.count > 1 {
            selected = Set(group.map { state.exercises[$0].id })
        } else {
            selected = [exerciseID]
            if index + 1 < state.exercises.count, !state.isInSuperset(state.exercises[index + 1].id) {
                selected.insert(state.exercises[index + 1].id)
            }
        }
    }

    private func save(_ ids: [String]) {
        guard !isSaving else { return }
        isSaving = true
        Task {
            await engine.setSuperset(of: exerciseID, members: ids, restSec: ids.isEmpty ? nil : rest)
            Haptics.tap()
            dismiss()
        }
    }
}

/// Le repos après chaque série de cet exercice (et le repos par défaut).
struct RestPicker: View {
    let engine: LiveWorkoutModel
    let exercise: LiveExercise

    @Environment(\.dismiss) private var dismiss
    @State private var seconds: Double = 90

    private var choices: [Double] {
        let base = SupersetPicker.restChoices
        return base.contains(seconds) ? base : (base + [seconds]).sorted()
    }

    var body: some View {
        NavigationStack {
            Form {
                Picker("workout.exercise.rest", selection: $seconds) {
                    ForEach(choices, id: \.self) { value in
                        Text(verbatim: value == 0 ? String(localized: "workout.rest.none") : WorkoutText.clock(value)).tag(value)
                    }
                }
                .pickerStyle(.wheel)
                .listRowBackground(Color.fadioSurface)
                if engine.state?.isInSuperset(exercise.id) == true {
                    Text("workout.superset.restNote")
                        .font(.footnote)
                        .foregroundStyle(Color.fadioInk2)
                        .listRowBackground(Color.fadioSurface)
                }
                Button("workout.rest.makeDefault") {
                    WorkoutCenter.shared.setDefaultRest(seconds)
                }
                .disabled(seconds == 0)
                .listRowBackground(Color.fadioSurface)
            }
            .workoutListBackground()
            .tint(Color.fadioViolet)
            .navigationTitle(Text(verbatim: exercise.name))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("action.cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("action.done") {
                        Task { await engine.setRest(seconds, for: exercise.id) }
                        dismiss()
                    }
                }
            }
            .onAppear { seconds = engine.restSec(after: exercise.id) }
        }
    }
}
