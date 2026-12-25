import SwiftUI
import FadioFeatures

/// « Avant de commencer » : la séance prévue, ce qui change depuis la dernière fois, et de quoi l'ajuster au calme.
struct WorkoutPreviewView: View {
    let model: WorkoutPreviewModel
    let close: () -> Void
    let begin: () -> Void

    @State private var isEditing = false
    @State private var replaced: LiveExercise?

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Button(action: close) {
                    Image(systemName: "xmark")
                        .font(.body.weight(.heavy))
                        .foregroundStyle(Color.fadioInk)
                        .frame(width: 44, height: 44)
                        .background(Color.fadioSurface, in: Circle())
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text("workout.close"))
                Spacer()
                if model.phase == .ready {
                    Button(isEditing ? LocalizedStringKey("action.ok") : LocalizedStringKey("workout.preview.edit")) {
                        withAnimation(FadioMotion.snappy) { isEditing.toggle() }
                    }
                    .buttonStyle(LiveLinkStyle())
                    .accessibilityIdentifier("workout.preview.edit")
                }
            }
            .padding(.horizontal, FadioSpacing.l)
            if model.phase == .ready { content } else { LoadingStateView() }
        }
        .background(Color.fadioBackground.ignoresSafeArea())
        .sheet(item: $replaced) { exercise in
            ExercisePickerView { picked in Task { await model.replace(exercise.id, with: picked) } }
        }
    }

    private var content: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: FadioSpacing.s) {
                HStack(spacing: FadioSpacing.s) {
                    VStack(alignment: .leading, spacing: FadioSpacing.xxs) {
                        Text(verbatim: model.name ?? String(localized: "workout.defaultName"))
                            .font(.system(.largeTitle, design: .rounded).weight(.heavy))
                            .foregroundStyle(Color.fadioInk)
                            .fixedSize(horizontal: false, vertical: true)
                            .accessibilityAddTraits(.isHeader)
                        Text("workout.preview.summary \(model.exercises.count) \(WorkoutText.duration(model.estimatedSec))")
                            .font(.subheadline)
                            .foregroundStyle(Color.fadioInk2)
                    }
                    Spacer(minLength: 0)
                    MascotView(pose: .letsgo, size: 92)
                }
                LiveCard(spacing: 0) {
                    ForEach(Array(model.exercises.enumerated()), id: \.element.id) { item in
                        if item.offset > 0 { Divider().overlay(Color.fadioLine) }
                        row(item.element, index: item.offset)
                        if !isEditing, let trend = model.stalls[item.element.id] { stall(trend, of: item.element) }
                    }
                }
                if let warmup = model.warmup, !isEditing {
                    LiveCard {
                        HStack(spacing: FadioSpacing.s) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("workout.warmup.title").font(.headline.weight(.heavy))
                                Text("workout.preview.warmup \(warmup.steps.count) \(warmup.exercise.name)")
                                    .font(.subheadline)
                                    .foregroundStyle(Color.fadioInk2)
                            }
                            Spacer(minLength: 0)
                            Button(model.addsWarmup ? LocalizedStringKey("workout.preview.warmup.added") : LocalizedStringKey("workout.preview.warmup.add")) {
                                model.addsWarmup.toggle()
                                Haptics.selection()
                            }
                            .buttonStyle(.fadioSecondary)
                            .accessibilityAddTraits(model.addsWarmup ? .isSelected : [])
                        }
                    }
                }
            }
            .padding(.horizontal, FadioSpacing.m)
            .padding(.bottom, FadioSpacing.l)
        }
        .safeAreaInset(edge: .bottom) {
            Button("workout.preview.start", action: begin)
                .buttonStyle(.fadioPrimary)
                .padding(.horizontal, FadioSpacing.m)
                .padding(.vertical, FadioSpacing.xs)
                .background(Color.fadioBackground)
                .accessibilityIdentifier("workout.preview.start")
        }
    }

    private func row(_ exercise: LiveExercise, index: Int) -> some View {
        HStack(spacing: FadioSpacing.s) {
            LiveExerciseThumb(exercise: exercise, size: 46)
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: exercise.name)
                    .font(.subheadline.weight(.heavy))
                    .fixedSize(horizontal: false, vertical: true)
                Text(verbatim: detail(exercise))
                    .font(.footnote.monospacedDigit())
                    .foregroundStyle(Color.fadioInk2)
            }
            .accessibilityElement(children: .combine)
            Spacer(minLength: 0)
            if isEditing {
                editButton(symbol: "arrow.up", "workout.exercise.moveUp", isOn: index > 0) { model.move(from: IndexSet(integer: index), to: index - 1) }
                editButton(symbol: "arrow.down", "workout.exercise.moveDown", isOn: index + 1 < model.exercises.count) {
                    model.move(from: IndexSet(integer: index), to: index + 2)
                }
                Menu {
                    Button { replaced = exercise } label: { Label("workout.live.swap", systemImage: "arrow.left.arrow.right") }
                    Button(role: .destructive) { withAnimation(FadioMotion.snappy) { model.remove(exercise.id) } } label: {
                        Label("workout.exercise.remove", systemImage: "trash")
                    }
                    .disabled(model.exercises.count < 2)
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.body.weight(.heavy))
                        .foregroundStyle(Color.fadioInk2)
                        .frame(width: 36, height: 44)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel(Text("workout.exercise.actions \(exercise.name)"))
            } else {
                if let gain = model.increaseKg(of: exercise) {
                    Text(verbatim: "+" + Format.load(gain))
                        .font(.subheadline.weight(.heavy).monospacedDigit())
                        .foregroundStyle(Color.fadioSuccessText)
                }
                if let letter = model.letter(of: exercise) { LetterChip(letter: letter) }
            }
        }
        .padding(.vertical, 10)
    }

    /// Une charge qui bloque, avec son conseil ; quand la fatigue se voit, la séance plus légère se prend d'un appui.
    private func stall(_ trend: LoadTrend, of exercise: LiveExercise) -> some View {
        let isLighter = model.isLighter(exercise)
        return VStack(alignment: .leading, spacing: FadioSpacing.xs) {
            LoadTrendText(trend: trend)
            if trend.kind == .tired {
                Button {
                    model.toggleLighter(exercise)
                    Haptics.selection()
                } label: {
                    Text(isLighter ? LocalizedStringKey("workout.stall.trying \(Format.load(trend.lighterKg))")
                                   : LocalizedStringKey("workout.stall.try \(Format.load(trend.lighterKg))"))
                }
                .buttonStyle(.fadioSecondary)
                .accessibilityAddTraits(isLighter ? .isSelected : [])
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.bottom, FadioSpacing.s)
    }

    private func editButton(symbol: String, _ label: LocalizedStringKey, isOn: Bool, action: @escaping () -> Void) -> some View {
        Button {
            withAnimation(FadioMotion.snappy, action)
            Haptics.selection()
        } label: {
            Image(systemName: symbol)
                .font(.subheadline.weight(.heavy))
                .foregroundStyle(isOn ? Color.fadioVioletText : Color.fadioInk3)
                .frame(width: 36, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!isOn)
        .accessibilityLabel(Text(label))
    }

    /// « 3 × 10, 22 kg », « 3 × 10, poids du corps », « 20 min ».
    private func detail(_ exercise: LiveExercise) -> String {
        if exercise.isCardio {
            if let previous = exercise.previous?.cardio?.durationSec { return WorkoutText.duration(previous) }
            return String(localized: "workout.category.cardio")
        }
        // Sans fourchette de répétitions, celles déjà prévues dans la séance.
        var plan = exercise.target?.setTarget ?? SetTarget(sets: exercise.sets.count, reps: .none)
        if plan.reps == .none, exercise.kind == .strength, let reps = exercise.sets.first(where: { $0.setType != .warmup })?.reps, reps > 0 {
            plan = SetTarget(sets: exercise.sets.count, repRangeMin: reps, repRangeMax: reps)
        }
        let target = WorkoutText.target(plan) ?? String(localized: "workout.target.sets \(exercise.sets.count)")
        if exercise.kind == .hold { return target }
        if let weight = model.weightKg(of: exercise), weight > 0 { return target + ", " + Format.load(weight) }
        let equipment = exercise.info?.equipment?.lowercased() ?? ""
        let isBodyweight = equipment.contains("body") || equipment == "none"
        return isBodyweight ? target + ", " + String(localized: "workout.exercise.unit.bodyweight").lowercased() : target
    }
}
