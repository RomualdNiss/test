import SwiftUI
import FadioFeatures

/// « Terminer la séance » : nom, horaires, notes, calories, pas et partage. Le même écran corrige une séance passée.
struct FinishWorkoutView: View {
    @Bindable var model: FinishWorkoutModel
    let back: () -> Void
    /// Supprimer la séance au lieu de l'enregistrer ; absent quand on corrige une séance passée.
    var delete: (() -> Void)?
    /// Enregistre ; le nom passé remplace un champ resté vide.
    let save: (String) async -> Void

    @State private var showsWheel = false
    @State private var showsHelp = false
    @State private var showsItems = false
    @State private var isLoaded = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: FadioSpacing.s) {
                    records
                    identity
                    notes
                    energy
                    if model.hasCardio { steps }
                    if !model.isEditing { share }
                    if let delete {
                        DeleteWorkoutButton(keepsPlan: false, action: delete)
                            .disabled(model.isSaving)
                    }
                }
                .padding(.horizontal, FadioSpacing.m)
                .padding(.bottom, FadioSpacing.l)
            }
            .scrollDismissesKeyboard(.interactively)
            .background(Color.fadioBackground.ignoresSafeArea())
            .navigationTitle(model.isEditing ? LocalizedStringKey("workout.finish.editTitle") : LocalizedStringKey("workout.finish.title"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(action: back) { Label("action.back", systemImage: "chevron.left") }
                        .disabled(model.isSaving)
                }
            }
            .keyboardDoneButton()
            .safeAreaInset(edge: .bottom) { footer }
        }
        .task {
            guard !isLoaded else { return }
            isLoaded = true
            if model.name.isEmpty, model.suggestion != nil { model.name = fallbackName }
            await model.load()
        }
        .sheet(isPresented: $showsWheel) {
            DurationSheet(title: "workout.finish.duration", initial: model.durationSec) { if let value = $0 { model.setDuration(value) } }
        }
    }

    private var fallbackName: String { WorkoutText.suggestedName(model.suggestion) }

    // MARK: Records, nom et horaires

    @ViewBuilder
    private var records: some View {
        if !model.newRecords.isEmpty {
            VStack(alignment: .leading, spacing: 2) {
                Text("workout.finish.records \(model.newRecords.count)")
                    .font(.headline.weight(.heavy))
                ForEach(model.newRecords) { record in
                    Text(verbatim: "\(record.exerciseName), \(WorkoutText.setLine(weightKg: record.weightKg, reps: record.reps))")
                        .font(.subheadline.monospacedDigit())
                }
            }
            .foregroundStyle(Color.fadioInk)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(FadioSpacing.m)
            .background(Color.fadioAmber.opacity(0.25), in: RoundedRectangle(cornerRadius: FadioRadius.card, style: .continuous))
            .accessibilityElement(children: .combine)
        }
    }

    private var identity: some View {
        LiveCard {
            LiveLabeledField(title: "workout.finish.name") {
                TextField(text: $model.name, prompt: Text(verbatim: fallbackName)) { Text("workout.finish.name") }
                    .submitLabel(.done)
                    .accessibilityIdentifier("workout.finish.name")
            }
            if model.suggestion != nil, model.name == fallbackName, case .muscles? = model.suggestion {
                Text("workout.finish.name.suggested")
                    .font(.footnote)
                    .foregroundStyle(Color.fadioInk2)
            }
            DatePicker(selection: Binding(get: { model.startedAt }, set: { model.setStart($0) }), in: ...Date.now) {
                Text("workout.finish.start").font(.body.weight(.semibold))
            }
            .tint(Color.fadioViolet)
            LiveDurationBox(title: "workout.totals.duration", seconds: model.durationSec) { showsWheel = true }
                .accessibilityIdentifier("workout.finish.duration")
            HStack(spacing: FadioSpacing.xs) {
                tile(model.completedSets.formatted(), "workout.finish.tile.sets")
                if model.volumeKg > 0 { tile(WorkoutText.volume(model.volumeKg), "workout.finish.tile.volume") }
                if model.distanceKm > 0 { tile(SocialFormat.km(model.distanceKm), "workout.finish.tile.distance") }
            }
            if model.skippedSets > 0 {
                Text("workout.finish.skipped \(model.skippedSets)")
                    .font(.footnote)
                    .foregroundStyle(Color.fadioInk2)
            }
        }
    }

    private func tile(_ value: String, _ title: LocalizedStringKey) -> some View {
        VStack(spacing: 0) {
            Text(verbatim: value)
                .font(.title3.weight(.heavy).monospacedDigit())
                .foregroundStyle(Color.fadioInk)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            Text(title)
                .font(.footnote)
                .foregroundStyle(Color.fadioInk2)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .padding(.vertical, FadioSpacing.xs)
        .frame(maxWidth: .infinity)
        .background(Color.fadioSurface2, in: RoundedRectangle(cornerRadius: FadioRadius.control, style: .continuous))
        .accessibilityElement(children: .combine)
    }

    private var notes: some View {
        LiveCard {
            LiveLabeledField(title: "workout.finish.notes") {
                TextField(text: $model.notes, prompt: Text("workout.finish.notes.placeholder"), axis: .vertical) { Text("workout.finish.notes") }
                    .font(.body)
                    .lineLimit(3...8)
                    .padding(.vertical, FadioSpacing.s)
            }
        }
    }

    // MARK: Calories

    private var energy: some View {
        LiveCard {
            HStack {
                Text("workout.energy.title")
                    .font(.headline.weight(.heavy))
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: 0)
                Button(showsHelp ? LocalizedStringKey("workout.energy.help.hide") : LocalizedStringKey("workout.energy.help")) {
                    withAnimation(FadioMotion.snappy) { showsHelp.toggle() }
                }
                .buttonStyle(LiveLinkStyle())
            }
            Picker("workout.energy.title", selection: Binding(get: { model.mode }, set: { model.chooseMode($0) })) {
                Text("workout.energy.automatic").tag(FinishWorkoutModel.EnergyMode.automatic)
                Text("workout.energy.manual").tag(FinishWorkoutModel.EnergyMode.manual)
            }
            .pickerStyle(.segmented)
            if model.mode == .manual { manual } else { automatic }
            intensity
            if showsHelp {
                VStack(alignment: .leading, spacing: FadioSpacing.xs) {
                    ForEach(WorkoutIntensity.allCases, id: \.self) { level in
                        (Text(Self.title(level)).bold().foregroundStyle(Color.fadioInk) + Text(verbatim: " : ") + Text(Self.help(level)))
                            .font(.footnote)
                            .foregroundStyle(Color.fadioInk2)
                    }
                }
            }
            if model.mode == .automatic, let estimate = model.estimate {
                Button(showsItems ? LocalizedStringKey("workout.energy.items.hide") : LocalizedStringKey("workout.energy.items")) {
                    withAnimation(FadioMotion.snappy) { showsItems.toggle() }
                }
                .buttonStyle(LiveLinkStyle())
                if showsItems { items(estimate) }
            }
        }
    }

    @ViewBuilder
    private var automatic: some View {
        if let estimate = model.estimate {
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(verbatim: Format.whole(estimate.activeCalories))
                        .font(.system(size: 44, weight: .heavy, design: .rounded))
                        .monospacedDigit()
                        .contentTransition(.numericText())
                        .animation(FadioMotion.snappy, value: estimate.activeCalories)
                    Text("workout.energy.unit").font(.headline)
                }
                .foregroundStyle(Color.fadioInk)
                Text("workout.energy.range \(Format.whole(estimate.rangeLow)) \(Format.whole(estimate.rangeHigh))")
                    .font(.subheadline.monospacedDigit())
                    .foregroundStyle(Color.fadioInk2)
            }
            .accessibilityElement(children: .combine)
        } else if model.isLoadingWeight {
            ProgressView().frame(maxWidth: .infinity, minHeight: 60)
        }
    }

    private var manual: some View {
        LiveLabeledField(title: "workout.energy.manual.label") {
            LiveNumberField(label: "workout.energy.manual.label", value: model.manualCalories, isWhole: true,
                            placeholder: String(localized: "workout.energy.manual.placeholder"), range: 0...20_000) { model.manualCalories = $0 }
        }
    }

    private var intensity: some View {
        let levels = WorkoutIntensity.allCases
        let index = Binding<Double>(get: { Double(levels.firstIndex(of: model.intensity) ?? 1) },
                                    set: { value in
            let level = levels[min(levels.count - 1, max(0, Int(value.rounded())))]
            guard level != model.intensity else { return }
            model.intensity = level
            Haptics.selection()
        })
        return VStack(spacing: FadioSpacing.xxs) {
            HStack {
                Text("workout.energy.intensity").font(.subheadline).foregroundStyle(Color.fadioInk2)
                Spacer(minLength: 0)
                Text(Self.title(model.intensity)).font(.subheadline.weight(.heavy)).foregroundStyle(Color.fadioInk)
            }
            .accessibilityHidden(true)
            Slider(value: index, in: 0...Double(levels.count - 1), step: 1) { Text("workout.energy.intensity") }
                .tint(Color.fadioViolet)
                .accessibilityValue(Text(Self.title(model.intensity)))
                .accessibilityIdentifier("workout.energy.intensity")
            HStack {
                ForEach(levels, id: \.self) { level in
                    Text(Self.title(level)).font(.caption).foregroundStyle(Color.fadioInk2)
                    if level != levels.last { Spacer(minLength: 0) }
                }
            }
            .accessibilityHidden(true)
        }
    }

    private func items(_ estimate: WorkoutCalorieEstimate) -> some View {
        VStack(alignment: .leading, spacing: FadioSpacing.xs) {
            ForEach(Array(estimate.items.enumerated()), id: \.offset) { item in
                HStack {
                    if let name = item.element.name, !name.isEmpty { Text(verbatim: name) } else { Text("workout.category.other") }
                    Spacer(minLength: FadioSpacing.xs)
                    Text(verbatim: SocialFormat.kcal(item.element.kcal)).fontWeight(.heavy).monospacedDigit()
                }
                .font(.subheadline)
                .accessibilityElement(children: .combine)
            }
            Text("workout.energy.items.note")
                .font(.footnote)
                .foregroundStyle(Color.fadioInk2)
        }
    }

    private static func title(_ level: WorkoutIntensity) -> LocalizedStringKey {
        switch level {
        case .low: return "workout.intensity.low"
        case .moderate: return "workout.intensity.moderate"
        case .sustained: return "workout.intensity.sustained"
        case .high: return "workout.intensity.high"
        }
    }

    private static func help(_ level: WorkoutIntensity) -> LocalizedStringKey {
        switch level {
        case .low: return "workout.intensity.low.help"
        case .moderate: return "workout.intensity.moderate.help"
        case .sustained: return "workout.intensity.sustained.help"
        case .high: return "workout.intensity.high.help"
        }
    }

    // MARK: Pas, partage, enregistrer

    private var steps: some View {
        LiveCard {
            LiveLabeledField(title: "workout.finish.steps") {
                LiveNumberField(label: "workout.finish.steps", value: model.steps, isWhole: true,
                                placeholder: String(localized: "workout.field.optional"), range: 0...200_000) { model.steps = $0 }
                    .accessibilityIdentifier("workout.finish.steps")
            }
            Text("workout.finish.steps.help")
                .font(.footnote)
                .foregroundStyle(Color.fadioInk2)
        }
    }

    private var share: some View {
        LiveCard {
            Toggle(isOn: $model.shares.animation(FadioMotion.snappy)) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("workout.finish.share").font(.headline.weight(.heavy))
                    Text(model.shares ? LocalizedStringKey("workout.finish.share.on") : LocalizedStringKey("workout.finish.share.off"))
                        .font(.subheadline)
                        .foregroundStyle(Color.fadioInk2)
                }
            }
            .tint(Color.fadioViolet)
            .accessibilityIdentifier("workout.finish.share")
            if model.shares {
                LiveLabeledField(title: "workout.finish.share.note") {
                    TextField(text: $model.shareNote, prompt: Text("workout.field.optional"), axis: .vertical) { Text("workout.finish.share.note") }
                        .lineLimit(1...4)
                        .padding(.vertical, FadioSpacing.s)
                }
            }
        }
    }

    private var footer: some View {
        VStack(spacing: FadioSpacing.xs) {
            if !model.isLoadingWeight, let problem = model.problem {
                Text(verbatim: Self.message(problem))
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Color.fadioCoralText)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity)
            }
            Button {
                Task { await save(fallbackName) }
            } label: {
                if model.isSaving { ProgressView().tint(.white) } else { Text("workout.finish.save") }
            }
            .buttonStyle(.fadioPrimary)
            .disabled(!model.canSave)
            .accessibilityIdentifier("workout.finish.save")
        }
        .padding(.horizontal, FadioSpacing.m)
        .padding(.vertical, FadioSpacing.xs)
        .background(Color.fadioBackground)
    }

    private static func message(_ problem: FinishWorkoutModel.Problem) -> String {
        switch problem {
        case .endsInFuture: return String(localized: "workout.finish.problem.future")
        case .shorterThanLaps(let seconds): return String(localized: "workout.finish.problem.laps \(WorkoutText.clock(seconds))")
        case .missingCalories: return String(localized: "workout.finish.problem.calories")
        case .noEstimate(.missingWeight): return String(localized: "workout.finish.problem.weight")
        case .noEstimate: return String(localized: "workout.finish.problem.estimate")
        }
    }
}
