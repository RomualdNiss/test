import SwiftUI
import FadioFeatures

/// « La feuille » : toute la séance en tableau, modifiable d'un appui.
struct LiveTableView: View {
    let engine: LiveWorkoutModel
    let state: LiveWorkoutState
    let present: (LiveSheet) -> Void

    var body: some View {
        ForEach(groups, id: \.first) { members in
            if members.count > 1 {
                superset(members)
            } else if let index = members.first {
                card(state.exercises[index])
            }
        }
        Button { present(.picker) } label: { Label("workout.addExercise", systemImage: "plus") }
            .buttonStyle(LiveQuietCardStyle())
            .accessibilityIdentifier("workout.addExercise")
    }

    /// Les exercices, un superset d'un seul tenant.
    private var groups: [[Int]] {
        state.exercises.indices.compactMap { index in
            let members = state.supersetMembers(of: index)
            return members.first == index ? members : nil
        }
    }

    private func superset(_ members: [Int]) -> some View {
        let rounds = members.map { state.exercises[$0].sets.count }.max() ?? 0
        return VStack(alignment: .leading, spacing: FadioSpacing.xs) {
            Text("workout.table.rounds \(WorkoutText.groupName(memberCount: members.count)) \(rounds)")
                .font(.footnote.weight(.heavy))
                .foregroundStyle(Color.fadioVioletText)
                .accessibilityAddTraits(.isHeader)
            ForEach(members, id: \.self) { card(state.exercises[$0]) }
        }
        .padding(.leading, FadioSpacing.s)
        .overlay(alignment: .leading) {
            Capsule().fill(Color.fadioViolet).frame(width: 3)
        }
    }

    @ViewBuilder
    private func card(_ exercise: LiveExercise) -> some View {
        let isCurrent = state.position.map { state.exercises[$0.exerciseIndex].id == exercise.id } ?? false
        if exercise.isCardio {
            CardioCard(engine: engine, exercise: exercise, lap: exercise.sets.first { !$0.completed }, isCurrent: isCurrent)
                .overlay(alignment: .topTrailing) {
                    LiveExerciseMenu(engine: engine, exercise: exercise, state: state, present: present)
                        .padding(FadioSpacing.xs)
                }
        } else {
            TableCard(engine: engine, state: state, exercise: exercise, isCurrent: isCurrent, present: present)
        }
    }
}

/// Un exercice : Avant, kg, répétitions, fait.
private struct TableCard: View {
    let engine: LiveWorkoutModel
    let state: LiveWorkoutState
    let exercise: LiveExercise
    let isCurrent: Bool
    let present: (LiveSheet) -> Void

    @State private var wheel: LiveSet?

    private var isHold: Bool { exercise.kind == .hold }

    var body: some View {
        LiveCard(isCurrent: isCurrent, spacing: FadioSpacing.xs) {
            HStack(spacing: FadioSpacing.s) {
                Button { present(.tool(.exercise, exerciseID: exercise.id)) } label: { LiveExerciseThumb(exercise: exercise) }
                    .buttonStyle(.plain)
                    .accessibilityLabel(Text("workout.live.technique"))
                VStack(alignment: .leading, spacing: 1) {
                    Text(verbatim: exercise.name)
                        .font(.subheadline.weight(.heavy))
                        .fixedSize(horizontal: false, vertical: true)
                    Text("workout.restShort \(WorkoutText.clock(engine.restSec(after: exercise.id)))")
                        .font(.footnote.monospacedDigit())
                        .foregroundStyle(Color.fadioInk2)
                }
                .accessibilityElement(children: .combine)
                .accessibilityAddTraits(.isHeader)
                Spacer(minLength: 0)
                if let letter = state.supersetLetter(of: exercise.id) { LetterChip(letter: letter) }
                LiveExerciseMenu(engine: engine, exercise: exercise, state: state, present: present)
            }
            VStack(spacing: 6) {
                HStack(spacing: FadioSpacing.xs) {
                    Color.clear.frame(width: 30, height: 1)
                    title("workout.table.before")
                    if isHold {
                        title("workout.cardio.duration")
                    } else {
                        title("workout.table.kg")
                        title("workout.table.reps")
                    }
                    Color.clear.frame(width: 40, height: 1)
                }
                .accessibilityHidden(true)
                ForEach(Array(exercise.sets.enumerated()), id: \.element.id) { item in
                    SwipeToDelete { delete(item.element) } content: { row(item.element, index: item.offset) }
                }
            }
            Button {
                engine.addSet(to: exercise.id)
                Haptics.tap()
            } label: {
                Label("workout.set.add", systemImage: "plus")
            }
            .buttonStyle(LiveLinkStyle())
            if let notes = exercise.notes, !notes.isEmpty {
                Text(verbatim: notes)
                    .font(.footnote)
                    .foregroundStyle(Color.fadioInk2)
            }
        }
        .sheet(item: $wheel) { set in
            DurationSheet(title: "workout.cardio.duration", initial: set.durationSec) { value in edit(set) { $0.durationSec = value } }
        }
    }

    private func title(_ key: LocalizedStringKey) -> some View {
        Text(key)
            .font(.caption.weight(.bold))
            .foregroundStyle(Color.fadioInk2)
            .frame(maxWidth: .infinity)
    }

    private func row(_ set: LiveSet, index: Int) -> some View {
        let isNow = isCurrent && exercise.firstIncompleteIndex == index
        return HStack(spacing: FadioSpacing.xs) {
            number(set, index: index, isNow: isNow)
            Text(verbatim: exercise.previous?.set(at: index).map(WorkoutText.previousShort) ?? "—")
                .font(.footnote.monospacedDigit())
                .foregroundStyle(Color.fadioInk2)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .frame(maxWidth: .infinity)
                .accessibilityLabel(Text("workout.table.before"))
                .accessibilityValue(Text(verbatim: exercise.previous?.set(at: index).map(WorkoutText.previousSet) ?? "—"))
            if isHold {
                Button { wheel = set } label: {
                    cell(set) { Text(verbatim: WorkoutText.clock(set.durationSec ?? 0)) }
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text("workout.cardio.duration"))
                .accessibilityValue(Text(verbatim: WorkoutText.clock(set.durationSec ?? 0)))
            } else {
                cell(set) {
                    LiveNumberField(label: "workout.flow.weight", value: set.weightKg, placeholder: "—", range: 0...1_000, isLive: !set.completed) { value in
                        edit(set) { $0.weightKg = value }
                    }
                }
                cell(set) {
                    LiveNumberField(label: "workout.reps", value: set.reps.map(Double.init), isWhole: true, placeholder: "—", range: 0...1_000,
                                    isLive: !set.completed) { value in
                        edit(set) { $0.reps = value.map { Int($0) } }
                    }
                }
            }
            check(set, index: index)
        }
    }

    private func cell<Content: View>(_ set: LiveSet, @ViewBuilder content: () -> Content) -> some View {
        content()
            .font(.subheadline.weight(.heavy).monospacedDigit())
            .foregroundStyle(Color.fadioInk)
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity, minHeight: 40)
            .background(set.completed ? Color.fadioViolet.opacity(0.12) : Color.fadioSurface2,
                        in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    /// Le numéro ouvre le menu de la série : type, supprimer.
    private func number(_ set: LiveSet, index: Int, isNow: Bool) -> some View {
        Menu {
            Picker("workout.set.type", selection: Binding(get: { set.setType }, set: { type in edit(set) { $0.setType = type } })) {
                ForEach(WorkoutSetType.allCases, id: \.self) { Text(verbatim: WorkoutText.setType($0)).tag($0) }
            }
            Button(role: .destructive) { delete(set) } label: {
                Label("workout.set.delete", systemImage: "trash")
            }
        } label: {
            Text(verbatim: set.setType == .normal ? String(index + 1) : String(WorkoutText.setTypeShort(set.setType).prefix(1)))
                .font(.subheadline.weight(.heavy).monospacedDigit())
                .foregroundStyle(isNow ? Color.white : set.setType == .normal ? Color.fadioInk2 : Color.fadioAmberText)
                .frame(width: 30, height: 30)
                .background(isNow ? Color.fadioVioletFill : Color.clear, in: Circle())
                .frame(minHeight: 40)
                .contentShape(Rectangle())
        }
        .accessibilityLabel(Text("workout.set.number \(index + 1)"))
        .accessibilityValue(Text(verbatim: WorkoutText.setType(set.setType)))
        .accessibilityHint(Text("workout.set.menuHint"))
    }

    private func check(_ set: LiveSet, index: Int) -> some View {
        Button {
            Task {
                if set.completed {
                    await engine.uncomplete(exerciseID: exercise.id, setID: set.id)
                } else {
                    await engine.complete(exerciseID: exercise.id, setID: set.id)
                }
            }
        } label: {
            Image(systemName: "checkmark")
                .font(.subheadline.weight(.heavy))
                .foregroundStyle(set.completed ? Color.white : Color.fadioInk3)
                .frame(width: 34, height: 34)
                .background(set.completed ? Color.fadioVioletFill : Color.fadioSurface2, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                .frame(width: 40, height: 40)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(verbatim: String(localized: "workout.set.number \(index + 1)") + ", "
            + (set.completed ? String(localized: "workout.set.markUndone") : String(localized: "workout.set.markDone"))))
    }

    private func delete(_ set: LiveSet) {
        Task { await engine.deleteSet(exerciseID: exercise.id, setID: set.id) }
    }

    private func edit(_ set: LiveSet, _ change: @escaping (inout LiveSet) -> Void) {
        Task { await engine.edit(exerciseID: exercise.id, setID: set.id, change) }
    }
}
