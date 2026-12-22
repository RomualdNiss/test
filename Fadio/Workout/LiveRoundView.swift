import SwiftUI
import FadioFeatures

/// Le tour d'un superset ou d'un triset, sur un seul écran : chaque exercice du tour avec sa charge et ses
/// répétitions, celui à faire en grand, les faits cochés. On enchaîne sans repos ; le repos vient à la fin du tour.
struct LiveRoundView: View {
    let engine: LiveWorkoutModel
    let round: LiveRound

    @State private var tool: LiveTool?
    @State private var center = WorkoutCenter.shared
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: FadioSpacing.s) {
            VStack(spacing: FadioSpacing.s) {
                if let state = engine.state, state.exercises.count > round.memberCount {
                    ExerciseProgressDots(state: state)
                }
                header
            }
            .padding(.horizontal)

            ScrollView {
                VStack(spacing: FadioSpacing.xs) {
                    ForEach(round.rows) { row in
                        if row.progress == .current {
                            CurrentRoundRow(engine: engine, row: row, tool: $tool)
                        } else {
                            Button {
                                engine.select(exerciseID: row.exercise.id)
                                Haptics.selection()
                            } label: {
                                CompactRoundRow(row: row)
                            }
                            .buttonStyle(.plain)
                            // Une série faite se corrige dans la liste de la séance.
                            .disabled(row.progress == .done)
                            .accessibilityHint(row.progress == .done ? Text(verbatim: "") : Text("workout.round.select.hint"))
                        }
                    }
                    if let current = round.current {
                        RPEPicker(value: current.set.rpe) { engine.setCurrentRPE($0) }
                            .padding(.top, FadioSpacing.xs)
                        LiveToolsRow(tool: $tool)
                    }
                }
                .padding(.horizontal)
                .padding(.bottom, FadioSpacing.xs)
                .animation(reduceMotion ? nil : FadioMotion.smooth, value: round)
            }
            .scrollBounceBehavior(.basedOnSize)

            buttons
                .padding(.horizontal)
        }
        .padding(.top)
        .padding(.bottom, FadioSpacing.xs)
        .sheet(item: $tool) { value in
            if let current = round.current {
                LiveToolSheet(tool: value, engine: engine, exercise: current.exercise, weightKg: current.set.weightKg,
                              catalogExercise: catalogExercise(current.exercise))
            }
        }
    }

    private var header: some View {
        HStack(alignment: .firstTextBaseline, spacing: FadioSpacing.xs) {
            VStack(alignment: .leading, spacing: 2) {
                Label {
                    Text(verbatim: WorkoutText.groupName(memberCount: round.memberCount))
                } icon: {
                    Image(systemName: "link")
                }
                .font(.caption.weight(.heavy))
                .textCase(.uppercase)
                .foregroundStyle(Color.fadioSkyText)
                Text("workout.round.position \(round.number) \(round.total)")
                    .font(.title2.weight(.heavy).monospacedDigit())
                    .foregroundStyle(Color.fadioInk)
            }
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)
            Spacer(minLength: 0)
            if let current = round.current {
                Text("workout.round.rest \(WorkoutText.clock(engine.restSec(after: current.exercise.id)))")
                    .font(.caption.weight(.semibold).monospacedDigit())
                    .foregroundStyle(Color.fadioInk2)
            }
        }
    }

    private var buttons: some View {
        VStack(spacing: FadioSpacing.xs) {
            Button {
                Task { await engine.completeCurrentSet() }
            } label: {
                Label {
                    if let following = round.following {
                        Text("workout.round.doneThen \(following.letter)")
                    } else {
                        Text("workout.round.finish")
                    }
                } icon: {
                    Image(systemName: "checkmark")
                }
                .font(.title2.weight(.heavy))
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .frame(maxWidth: .infinity, minHeight: 68)
            }
            .buttonStyle(.fadioPrimary)
            .accessibilityIdentifier("workout.round.done")
            .accessibilityHint(round.following == nil ? Text("workout.done.hint") : Text("workout.round.noRest.hint"))
            if round.remaining.count > 1 {
                Button {
                    Task { await engine.completeCurrentRound() }
                } label: {
                    Label("workout.round.completeAll", systemImage: "checkmark.circle.badge.plus")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(LiveGlassButtonStyle())
                .accessibilityIdentifier("workout.round.completeAll")
                .accessibilityHint(Text("workout.round.completeAll.hint"))
            }
        }
    }

    private func catalogExercise(_ exercise: LiveExercise) -> Exercise? {
        center.catalog?.exercise(id: exercise.exerciseId) ?? Exercise(id: exercise.exerciseId, name: exercise.name)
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
        case .upcoming: return LivePalette.control
        }
    }
}

/// Un exercice du tour déjà fait, ou à venir : une ligne.
private struct CompactRoundRow: View {
    let row: LiveRound.Row

    var body: some View {
        HStack(spacing: FadioSpacing.s) {
            RoundLetterBadge(letter: row.letter, progress: row.progress)
            Text(verbatim: row.exercise.name)
                .font(.headline)
                .foregroundStyle(row.progress == .done ? Color.fadioInk2 : Color.fadioInk)
                .lineLimit(2)
                .multilineTextAlignment(.leading)
            Spacer(minLength: FadioSpacing.xs)
            Text(verbatim: WorkoutText.setLine(row.set))
                .font(.subheadline.weight(.bold).monospacedDigit())
                .foregroundStyle(row.progress == .done ? Color.fadioSuccessText : Color.fadioInk2)
        }
        .padding(.horizontal, FadioSpacing.s)
        .frame(minHeight: 56)
        .background(LivePalette.panel, in: RoundedRectangle(cornerRadius: FadioRadius.card, style: .continuous))
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: "\(row.letter), \(row.exercise.name), \(WorkoutText.setLine(row.set))"))
        .accessibilityValue(row.progress == .done ? Text("workout.round.state.done") : Text("workout.round.state.upcoming"))
    }
}

/// L'exercice à faire maintenant : en grand, avec le réglage du poids et des répétitions.
private struct CurrentRoundRow: View {
    let engine: LiveWorkoutModel
    let row: LiveRound.Row
    @Binding var tool: LiveTool?

    @ScaledMetric(relativeTo: .largeTitle) private var numberSize: CGFloat = 46
    /// Côte à côte sur un iPhone courant : les exercices suivants du tour restent visibles.
    @ScaledMetric(relativeTo: .largeTitle) private var compactSize: CGFloat = 30
    @State private var editing: LiveEditedValue?

    var body: some View {
        VStack(alignment: .leading, spacing: FadioSpacing.s) {
            HStack(spacing: FadioSpacing.s) {
                RoundLetterBadge(letter: row.letter, progress: .current, size: 38)
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: row.exercise.name)
                        .font(.title3.weight(.bold))
                        .foregroundStyle(Color.fadioInk)
                        .multilineTextAlignment(.leading)
                    if let detail {
                        Text(verbatim: detail)
                            .font(.caption.weight(.semibold).monospacedDigit())
                            .foregroundStyle(Color.fadioInk2)
                    }
                }
                Spacer(minLength: 0)
                Button {
                    tool = .exercise
                } label: {
                    Image(systemName: "info.circle")
                        .font(.title3)
                        .foregroundStyle(Color.fadioVioletText)
                        .frame(width: 44, height: 44)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text("workout.live.technique"))
            }
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .top, spacing: FadioSpacing.xs) { controls(size: numberSize) }
                HStack(alignment: .top, spacing: FadioSpacing.xs) { controls(size: compactSize) }
                VStack(spacing: FadioSpacing.xs) { controls(size: numberSize) }
            }
        }
        .padding(FadioSpacing.s)
        .background(LivePalette.panel, in: RoundedRectangle(cornerRadius: FadioRadius.card, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: FadioRadius.card, style: .continuous)
                .strokeBorder(Color.fadioViolet, lineWidth: 2)
        }
        .sheet(item: $editing) { value in
            LiveValueSheet(engine: engine, exerciseID: row.exercise.id, set: row.set, value: value)
        }
    }

    /// « Objectif 3 × 8–10 · Dernière fois 40 kg × 10 ».
    private var detail: String? {
        var parts: [String] = []
        if let target = row.exercise.target.flatMap({ WorkoutText.target($0.setTarget) }) {
            parts.append(String(localized: "workout.goal \(target)"))
        }
        if let previous = row.exercise.previous, previous.weightKg != nil || previous.reps != nil {
            parts.append(String(localized: "workout.lastTime \(WorkoutText.setLine(weightKg: previous.weightKg, reps: previous.reps))"))
        }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    @ViewBuilder
    private func controls(size: CGFloat) -> some View {
        ValueControl(title: "workout.weight", value: row.set.weightKg.map(Format.kg) ?? "—", size: size,
                     decrement: { engine.adjustCurrentWeight(by: -2.5) },
                     increment: { engine.adjustCurrentWeight(by: 2.5) },
                     edit: { editing = .weight })
        ValueControl(title: "workout.reps", value: row.set.reps.map { String($0) } ?? "—", size: size,
                     decrement: { engine.adjustCurrentReps(by: -1) },
                     increment: { engine.adjustCurrentReps(by: 1) },
                     edit: { editing = .reps })
    }
}

/// Pendant le repos : les lignes du tour qui vient, pour préparer les charges.
struct NextRoundCard: View {
    let round: LiveRound

    var body: some View {
        VStack(alignment: .leading, spacing: FadioSpacing.xs) {
            Text("workout.round.next \(round.number) \(round.total)")
                .font(.caption.weight(.heavy).monospacedDigit())
                .textCase(.uppercase)
                .foregroundStyle(Color.fadioInk2)
            ForEach(round.rows) { row in
                HStack(spacing: FadioSpacing.xs) {
                    RoundLetterBadge(letter: row.letter, progress: row.progress, size: 26)
                    Text(verbatim: row.exercise.name)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Color.fadioInk)
                        .lineLimit(1)
                    Spacer(minLength: FadioSpacing.xs)
                    Text(verbatim: WorkoutText.setLine(row.set))
                        .font(.subheadline.weight(.bold).monospacedDigit())
                        .foregroundStyle(Color.fadioInk)
                        .lineLimit(1)
                }
                .accessibilityElement(children: .combine)
            }
        }
        .padding(FadioSpacing.m)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(LivePalette.panel, in: RoundedRectangle(cornerRadius: FadioRadius.card, style: .continuous))
        .padding(.horizontal)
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
