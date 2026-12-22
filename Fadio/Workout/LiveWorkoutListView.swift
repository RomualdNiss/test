import SwiftUI
import FadioFeatures

/// Toute la séance : exercices et séries, réordonner, supersets, ajouter ou retirer.
struct LiveWorkoutListView: View {
    let engine: LiveWorkoutModel

    @Environment(\.dismiss) private var dismiss
    @State private var showsPicker = false
    @State private var editedSet: EditedSet?
    @State private var restExercise: LiveExercise?
    @State private var supersetExercise: LiveExercise?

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
                        Label("workout.addExercise", systemImage: "plus")
                    }
                    .buttonStyle(.fadioSecondaryWide)
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets(top: FadioSpacing.xs, leading: 0, bottom: FadioSpacing.xs, trailing: 0))
                }
            }
            .workoutListBackground()
            .tint(Color.fadioViolet)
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
            .sheet(item: $supersetExercise) { exercise in
                SupersetPicker(engine: engine, exerciseID: exercise.id)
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
                .listRowBackground(isCurrent(exercise, index, state) ? Color.fadioViolet.opacity(0.14) : Color.fadioSurface)
                .swipeActions {
                    Button("workout.set.delete", role: .destructive) {
                        Task { await engine.deleteSet(exerciseID: exercise.id, setID: set.id) }
                    }
                }
            }
            Button {
                engine.addSet(to: exercise.id)
                Haptics.tap()
            } label: {
                Label("workout.set.add", systemImage: "plus")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Color.fadioVioletText)
                    .frame(minHeight: 44)
            }
            .listRowBackground(Color.fadioSurface)
        } header: {
            header(for: exercise, in: state)
        }
    }

    private func isCurrent(_ exercise: LiveExercise, _ index: Int, _ state: LiveWorkoutState) -> Bool {
        guard let position = state.position else { return false }
        return state.exercises[position.exerciseIndex].id == exercise.id && position.setIndex == index
    }

    private func header(for exercise: LiveExercise, in state: LiveWorkoutState) -> some View {
        let done = exercise.sets.filter(\.completed).count
        let finished = done == exercise.sets.count && !exercise.sets.isEmpty
        let headerSymbol = finished ? "checkmark" : "dumbbell.fill"
        return HStack(spacing: FadioSpacing.s) {
            FadioIconBadge(systemName: headerSymbol, color: finished ? .fadioSuccess : .fadioCoral, size: 32)
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: exercise.name)
                    .font(.headline)
                    .foregroundStyle(Color.fadioInk)
                    .textCase(nil)
                HStack(spacing: FadioSpacing.xs) {
                    Text("workout.list.setsDone \(done) \(exercise.sets.count)")
                        .monospacedDigit()
                    if let index = state.index(ofExercise: exercise.id), let letter = state.supersetLetter(of: exercise.id) {
                        Label {
                            Text(verbatim: WorkoutText.groupName(memberCount: state.supersetMembers(of: index).count) + " · " + letter)
                        } icon: {
                            Image(systemName: "link")
                        }
                        .foregroundStyle(Color.fadioSkyText)
                    }
                    Text("workout.restShort \(WorkoutText.clock(engine.restSec(after: exercise.id)))")
                        .monospacedDigit()
                }
                .font(.caption.weight(.semibold))
                .foregroundStyle(Color.fadioInk2)
                .textCase(nil)
            }
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)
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
                if state.exercises.count > 1 {
                    Button {
                        supersetExercise = exercise
                    } label: {
                        if state.isInSuperset(exercise.id) {
                            Label("workout.superset.edit", systemImage: "link")
                        } else {
                            Label("workout.superset.create", systemImage: "link")
                        }
                    }
                }
                if state.isInSuperset(exercise.id) {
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
                    .foregroundStyle(Color.fadioVioletText)
                    .frame(width: 44, height: 44)
            }
            .accessibilityLabel(Text("workout.exercise.actions \(exercise.name)"))
        }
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
        HStack(spacing: FadioSpacing.s) {
            Button(action: edit) {
                HStack(spacing: FadioSpacing.s) {
                    Text(verbatim: String(index + 1))
                        .font(.subheadline.weight(.bold).monospacedDigit())
                        .foregroundStyle(isCurrent ? Color.white : Color.fadioInk2)
                        .frame(width: 30, height: 30)
                        .background(isCurrent ? Color.fadioViolet : Color.fadioSurface2, in: Circle())
                        .accessibilityHidden(true)
                    Text("workout.set.number \(index + 1)")
                        .font(.subheadline)
                        .foregroundStyle(Color.fadioInk2)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                    if set.setType != .normal {
                        Text(verbatim: WorkoutText.setType(set.setType))
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(Color.fadioSkyText)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Color.fadioSky.opacity(0.15), in: Capsule())
                    }
                    Spacer(minLength: FadioSpacing.xs)
                    Text(verbatim: WorkoutText.setLine(set))
                        .font(.body.monospacedDigit().weight(isCurrent || set.completed ? .bold : .regular))
                        .foregroundStyle(set.completed || isCurrent ? Color.fadioInk : Color.fadioInk2)
                }
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHint(Text("workout.set.editHint"))
            Button(action: toggle) {
                Image(systemName: checkSymbol)
                    .font(.title2.weight(.semibold))
                    .foregroundStyle(set.completed ? Color.fadioSuccessText : Color.fadioInk3)
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text(set.completed ? LocalizedStringKey("workout.set.markUndone") : LocalizedStringKey("workout.set.markDone")))
        }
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
                        .font(.title3.monospacedDigit())
                    TextField("workout.reps.placeholder", text: $reps)
                        .keyboardType(.numberPad)
                        .font(.title3.monospacedDigit())
                    Picker("workout.set.type", selection: $type) {
                        ForEach(WorkoutSetType.allCases, id: \.self) { type in
                            Text(verbatim: WorkoutText.setType(type)).tag(type)
                        }
                    }
                } header: {
                    Text(verbatim: exercise.name)
                }
                .listRowBackground(Color.fadioSurface)
            }
            .workoutListBackground()
            .tint(Color.fadioViolet)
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
