import SwiftUI
import FadioFeatures

/// Toute la séance : exercices et séries, réordonner, supersets, ajouter ou retirer.
struct LiveWorkoutListView: View {
    let engine: LiveWorkoutModel

    @Environment(\.dismiss) private var dismiss
    @State private var showsPicker = false
    @State private var editedSet: EditedSet?
    @State private var restExercise: LiveExercise?

    struct EditedSet: Identifiable {
        let exercise: LiveExercise
        let set: LiveSet
        var id: String { exercise.id + "/" + set.id }
    }

    var body: some View {
        NavigationStack {
            List {
                if let state = engine.state {
                    ForEach(state.exercises) { exercise in
                        section(for: exercise, in: state)
                    }
                }
                Section {
                    Button {
                        showsPicker = true
                    } label: {
                        Label("workout.addExercise", systemImage: "plus.circle.fill")
                            .frame(minHeight: 44)
                    }
                }
            }
            .navigationTitle("workout.list.title")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("action.done") { dismiss() } }
            }
            .sheet(isPresented: $showsPicker) {
                ExercisePickerView { exercise in
                    Task { await engine.addExercise(exercise) }
                }
            }
            .sheet(item: $editedSet) { edited in
                SetEditor(engine: engine, exercise: edited.exercise, set: edited.set)
                    .presentationDetents([.medium])
            }
            .sheet(item: $restExercise) { exercise in
                RestPicker(engine: engine, exercise: exercise)
                    .presentationDetents([.medium])
            }
        }
    }

    @ViewBuilder
    private func section(for exercise: LiveExercise, in state: LiveWorkoutState) -> some View {
        Section {
            ForEach(Array(exercise.sets.enumerated()), id: \.element.id) { item in
                let index = item.offset
                let set = item.element
                SetRow(index: index, set: set, isCurrent: isCurrent(exercise, index, state)) {
                    Task {
                        if set.completed {
                            await engine.uncomplete(exerciseID: exercise.id, setID: set.id)
                        } else {
                            await engine.complete(exerciseID: exercise.id, setID: set.id)
                        }
                    }
                } edit: {
                    editedSet = EditedSet(exercise: exercise, set: set)
                }
                .swipeActions {
                    Button("workout.set.delete", role: .destructive) {
                        Task { await engine.deleteSet(exerciseID: exercise.id, setID: set.id) }
                    }
                }
            }
            Button {
                engine.addSet(to: exercise.id)
            } label: {
                Label("workout.set.add", systemImage: "plus")
                    .frame(minHeight: 44)
            }
        } header: {
            header(for: exercise, in: state)
        }
    }

    private func isCurrent(_ exercise: LiveExercise, _ index: Int, _ state: LiveWorkoutState) -> Bool {
        guard let position = state.position else { return false }
        return state.exercises[position.exerciseIndex].id == exercise.id && position.setIndex == index
    }

    private func header(for exercise: LiveExercise, in state: LiveWorkoutState) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: exercise.name)
                    .font(.headline)
                    .foregroundStyle(.primary)
                    .textCase(nil)
                HStack(spacing: 8) {
                    if exercise.supersetGroup != nil {
                        Label("workout.superset", systemImage: "link")
                            .foregroundStyle(Color("Sky"))
                    }
                    Text("workout.restShort \(WorkoutText.clock(exercise.restSec ?? engine.defaultRestSec))")
                }
                .font(.caption)
                .textCase(nil)
            }
            Spacer()
            Menu {
                Button {
                    engine.select(exerciseID: exercise.id)
                    dismiss()
                } label: {
                    Label("workout.exercise.doNow", systemImage: "play")
                }
                if let index = state.index(ofExercise: exercise.id) {
                    if index > 0 {
                        Button {
                            Task { await engine.moveExercises(from: IndexSet(integer: index), to: index - 1) }
                        } label: {
                            Label("workout.exercise.moveUp", systemImage: "arrow.up")
                        }
                    }
                    if index + 1 < state.exercises.count {
                        Button {
                            Task { await engine.moveExercises(from: IndexSet(integer: index), to: index + 2) }
                        } label: {
                            Label("workout.exercise.moveDown", systemImage: "arrow.down")
                        }
                    }
                }
                if let next = nextExercise(after: exercise, in: state) {
                    Button {
                        Task { await engine.makeSuperset([exercise.id, next.id]) }
                    } label: {
                        Label("workout.exercise.supersetWith \(next.name)", systemImage: "link")
                    }
                }
                if exercise.supersetGroup != nil {
                    Button {
                        Task { await engine.removeFromSuperset(exercise.id) }
                    } label: {
                        Label("workout.exercise.unlink", systemImage: "link.badge.plus")
                    }
                }
                Button {
                    restExercise = exercise
                } label: {
                    Label("workout.exercise.rest", systemImage: "timer")
                }
                Button(role: .destructive) {
                    Task { await engine.removeExercise(exercise.id) }
                } label: {
                    Label("workout.exercise.remove", systemImage: "trash")
                }
            } label: {
                Image(systemName: "ellipsis.circle")
                    .font(.title3)
                    .frame(width: 44, height: 44)
            }
            .accessibilityLabel(Text("workout.exercise.actions \(exercise.name)"))
        }
    }

    private func nextExercise(after exercise: LiveExercise, in state: LiveWorkoutState) -> LiveExercise? {
        guard let index = state.index(ofExercise: exercise.id), index + 1 < state.exercises.count else { return nil }
        let next = state.exercises[index + 1]
        if let group = exercise.supersetGroup, next.supersetGroup == group { return nil }
        return next
    }
}

private struct SetRow: View {
    let index: Int
    let set: LiveSet
    let isCurrent: Bool
    let toggle: () -> Void
    let edit: () -> Void

    private var checkSymbol: String { self.set.completed ? "checkmark.circle.fill" : "circle" }

    var body: some View {
        HStack(spacing: 12) {
            Button(action: toggle) {
                Image(systemName: checkSymbol)
                    .font(.title2)
                    .foregroundStyle(set.completed ? Color("Success") : Color.secondary)
                    .frame(width: 44, height: 44)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text(set.completed ? LocalizedStringKey("workout.set.markUndone") : LocalizedStringKey("workout.set.markDone")))
            Button(action: edit) {
                HStack {
                    Text("workout.set.number \(index + 1)")
                        .foregroundStyle(.secondary)
                    if set.setType != .normal {
                        Text(verbatim: WorkoutText.setType(set.setType))
                            .font(.caption.weight(.semibold))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Color("Sky").opacity(0.15), in: Capsule())
                    }
                    Spacer()
                    Text(verbatim: WorkoutText.setLine(set))
                        .font(.body.monospacedDigit().weight(isCurrent ? .bold : .regular))
                        .foregroundStyle(.primary)
                }
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHint(Text("workout.set.editHint"))
        }
        .listRowBackground(isCurrent ? Color.accentColor.opacity(0.12) : nil)
    }
}

/// Corriger une série : poids, répétitions, type.
private struct SetEditor: View {
    let engine: LiveWorkoutModel
    let exercise: LiveExercise
    let set: LiveSet

    @Environment(\.dismiss) private var dismiss
    @State private var weight = ""
    @State private var reps = ""
    @State private var type: WorkoutSetType = .normal

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("workout.weight.placeholder", text: $weight)
                        .keyboardType(.decimalPad)
                    TextField("workout.reps.placeholder", text: $reps)
                        .keyboardType(.numberPad)
                    Picker("workout.set.type", selection: $type) {
                        ForEach(WorkoutSetType.allCases, id: \.self) { type in
                            Text(verbatim: WorkoutText.setType(type)).tag(type)
                        }
                    }
                } header: {
                    Text(verbatim: exercise.name)
                }
            }
            .navigationTitle("workout.set.edit")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("action.cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("action.done") {
                        let w = Double(weight.replacingOccurrences(of: ",", with: "."))
                        let r = Int(reps)
                        Task { await engine.update(exerciseID: exercise.id, setID: set.id, weightKg: .some(w), reps: .some(r), setType: type) }
                        dismiss()
                    }
                }
            }
            .onAppear {
                weight = set.weightKg.map { $0.formatted(.number.precision(.fractionLength(0...2))) } ?? ""
                reps = set.reps.map { String($0) } ?? ""
                type = set.setType
            }
        }
    }
}

/// Le repos après chaque série de cet exercice (et le repos par défaut).
private struct RestPicker: View {
    let engine: LiveWorkoutModel
    let exercise: LiveExercise

    @Environment(\.dismiss) private var dismiss
    @State private var seconds: Double = 90

    private let choices: [Double] = [0, 30, 45, 60, 75, 90, 120, 150, 180, 240, 300]

    var body: some View {
        NavigationStack {
            Form {
                Picker("workout.exercise.rest", selection: $seconds) {
                    ForEach(choices, id: \.self) { value in
                        Text(verbatim: value == 0 ? String(localized: "workout.rest.none") : WorkoutText.clock(value)).tag(value)
                    }
                }
                .pickerStyle(.wheel)
                Button("workout.rest.makeDefault") {
                    WorkoutCenter.shared.setDefaultRest(seconds)
                }
                .disabled(seconds == 0)
            }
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
            .onAppear { seconds = exercise.restSec ?? engine.defaultRestSec }
        }
    }
}
