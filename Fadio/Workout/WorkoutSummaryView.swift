import SwiftUI
import FadioFeatures

/// Le bilan d'une séance terminée : records, muscles, prochaine fois, partage, correction.
struct WorkoutSummaryView: View {
    let sessionId: String

    @Environment(\.fadioContext) private var context
    @Environment(AppModel.self) private var app
    @Environment(AppRouter.self) private var router
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var model: WorkoutSummaryModel?
    @State private var appeared = false
    @State private var edited: FinishWorkoutModel?
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @ScaledMetric(relativeTo: .largeTitle) private var heroSize: CGFloat = 160

    var body: some View {
        NavigationStack {
            Group {
                if let model {
                    content(model)
                } else {
                    LoadingStateView()
                }
            }
            .background(Color.fadioBackground)
            .toolbar(.hidden, for: .navigationBar)
        }
        .task(id: app.syncGeneration) {
            if model == nil {
                let center = WorkoutCenter.shared
                let local = center.engine?.lastFinished?.sessionId == sessionId ? center.engine?.lastFinished : nil
                model = WorkoutSummaryModel(context: context, sessionId: sessionId, local: local,
                                            completion: local == nil ? nil : center.engine?.lastCompletion, resolver: center.resolver)
            }
            await model?.load()
        }
    }

    @ViewBuilder
    private func content(_ model: WorkoutSummaryModel) -> some View {
        ScrollView {
            VStack(spacing: FadioSpacing.m) {
                // Le moment de célébration (DA : pose Celebrate, plus grande que dans les écrans de données).
                VStack(spacing: FadioSpacing.xxs) {
                    if !dynamicTypeSize.isAccessibilitySize {
                        MascotView(pose: .celebrate, size: min(heroSize, 170))
                            .scaleEffect(appeared || reduceMotion ? 1 : 0.6)
                            .opacity(appeared || reduceMotion ? 1 : 0)
                    }
                    Text("workout.summary.title")
                        .font(.system(.largeTitle, design: .rounded).weight(.heavy))
                        .foregroundStyle(Color.fadioInk)
                        .multilineTextAlignment(.center)
                        .accessibilityAddTraits(.isHeader)
                    if let subtitle = subtitle(model) {
                        Text(verbatim: subtitle)
                            .font(.headline)
                            .foregroundStyle(Color.fadioInk2)
                            .multilineTextAlignment(.center)
                    }
                }
                .onAppear {
                    guard !appeared else { return }
                    Haptics.success()
                    if reduceMotion { appeared = true } else { withAnimation(.bouncy(duration: 0.6)) { appeared = true } }
                }

                recordsSection(model)

                if let totals = model.totals {
                    TotalsGrid(totals: totals, duration: model.duration(now: context.now()))
                }
                if !model.muscles.isEmpty { MusclesCard(shares: model.muscles) }
                nextTime(model)
                if model.completion?.shares == true {
                    FadioCard {
                        Label(model.isWaitingForSync ? LocalizedStringKey("workout.summary.sharedLater") : LocalizedStringKey("workout.summary.shared"),
                              systemImage: "person.2.fill")
                            .font(.headline.weight(.heavy))
                    }
                }

                if !model.isWaitingForSync {
                    Button("workout.summary.image") {
                        let id = model.session?.id ?? sessionId
                        close()
                        Task {
                            // Laisse le plein écran se fermer avant d'ouvrir la feuille de partage.
                            try? await Task.sleep(for: .milliseconds(500))
                            router.present(.you(.shareWorkout(sessionId: id)))
                        }
                    }
                    .buttonStyle(.fadioSecondaryWide)
                }
                if let session = model.session {
                    Button("workout.summary.edit") { edited = FinishWorkoutModel(context: context, session: session) }
                        .buttonStyle(.fadioSecondaryWide)
                }
            }
            .padding(.horizontal)
            .padding(.bottom, FadioSpacing.xl)
        }
        .background(Color.fadioBackground)
        .safeAreaInset(edge: .bottom) {
            Button("workout.close") { close() }
                .buttonStyle(.fadioPrimary)
                .padding(.horizontal, FadioSpacing.m)
                .padding(.vertical, FadioSpacing.xs)
                .background(Color.fadioBackground)
                .accessibilityIdentifier("workout.summary.close")
        }
        .sheet(item: $edited) { draft in
            EditWorkoutSheet(model: draft) {
                // Ce qu'on vient de corriger remplace ce que l'écran de fin avait enregistré.
                self.model = WorkoutSummaryModel(context: context, sessionId: sessionId, local: model.local,
                                                 completion: Self.merged($0, model.completion), resolver: WorkoutCenter.shared.resolver)
                await self.model?.load()
            }
        }
    }

    private static func merged(_ edited: WorkoutCompletion, _ old: WorkoutCompletion?) -> WorkoutCompletion {
        var result = edited
        result.shares = old?.shares ?? false
        return result
    }

    /// « La prochaine fois » : la charge conseillée, d'après ce qu'on vient de faire.
    @ViewBuilder
    private func nextTime(_ model: WorkoutSummaryModel) -> some View {
        let list = model.local.map { NextTimeSuggestion.list($0) } ?? []
        if !list.isEmpty {
            FadioCard {
                Text("workout.summary.nextTime")
                    .font(.headline.weight(.heavy))
                    .accessibilityAddTraits(.isHeader)
                ForEach(list) { item in
                    HStack {
                        Text(verbatim: item.name)
                        Spacer(minLength: FadioSpacing.xs)
                        Text(verbatim: WorkoutText.setLine(weightKg: item.weightKg, reps: item.reps))
                            .fontWeight(.heavy)
                            .monospacedDigit()
                    }
                    .font(.subheadline)
                    .accessibilityElement(children: .combine)
                }
            }
        }
    }

    /// Seulement s'il y en a : une séance sans record n'a rien à se faire dire.
    @ViewBuilder
    private func recordsSection(_ model: WorkoutSummaryModel) -> some View {
        if !model.records.isEmpty {
            VStack(alignment: .leading, spacing: FadioSpacing.s) {
                FadioSectionHeader("workout.summary.records") {
                    Text(verbatim: String(model.records.count))
                        .font(.subheadline.weight(.bold).monospacedDigit())
                        .foregroundStyle(Color.fadioAmberText)
                }
                ForEach(model.records) { record in
                    SummaryRecordCard(record: record, value: recordValue(record))
                }
            }
        } else if model.isWaitingForSync {
            Label("workout.summary.waitingSync", systemImage: "icloud.and.arrow.up")
                .font(.subheadline)
                .foregroundStyle(Color.fadioInk2)
        }
    }

    /// « Push, 52 min, 310 kcal ».
    private func subtitle(_ model: WorkoutSummaryModel) -> String? {
        var parts: [String] = []
        if let name = model.name, !name.isEmpty { parts.append(name) }
        if let duration = model.duration(now: context.now()), duration >= 60 { parts.append(WorkoutText.duration(duration)) }
        if let calories = model.calories, calories > 0 { parts.append(SocialFormat.kcal(calories)) }
        return parts.isEmpty ? nil : parts.joined(separator: ", ")
    }

    private func recordValue(_ record: PersonalRecord) -> String {
        if let weight = record.weightKg, let reps = record.reps { return WorkoutText.setLine(weightKg: weight, reps: reps) }
        if let e1rm = record.estimatedOneRepMaxKg { return Format.kg(e1rm) }
        if let value = record.value { return Format.load(value) }
        return "—"
    }

    private func close() {
        WorkoutCenter.shared.engine?.reset()
        router.dismissFullScreen()
    }
}

/// Un record de la séance : médaille ambre → corail, exercice, valeur en gros chiffres.
private struct SummaryRecordCard: View {
    let record: PersonalRecord
    let value: String

    var body: some View {
        FadioCard(style: .tinted(.fadioAmber)) {
            HStack(spacing: FadioSpacing.s) {
                Image(systemName: "trophy.fill")
                    .font(.title3.weight(.bold))
                    .foregroundStyle(Color.white)
                    .frame(width: 44, height: 44)
                    .background(Color.fadioCoral, in: Circle())
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: record.exerciseName ?? String(localized: "workout.record.generic"))
                        .font(.headline)
                        .foregroundStyle(Color.fadioInk)
                    Text(verbatim: WorkoutText.recordKind(record))
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Color.fadioAmberText)
                }
                Spacer(minLength: FadioSpacing.xs)
                Text(verbatim: value)
                    .font(.system(.title3, design: .rounded).weight(.heavy).monospacedDigit())
                    .foregroundStyle(Color.fadioInk)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

/// Corriger une séance déjà enregistrée : nom, notes, horaires, calories.
struct EditWorkoutSheet: View {
    let model: FinishWorkoutModel
    let saved: (WorkoutCompletion) async -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var failed = false

    var body: some View {
        FinishWorkoutView(model: model, back: { dismiss() }, delete: nil) { name in
            do {
                try await model.saveEdits(fallbackName: name)
                await saved(model.completion(fallbackName: name))
                Haptics.success()
                dismiss()
            } catch {
                failed = true
            }
        }
        .alert("workout.finish.saveFailed", isPresented: $failed) { Button("action.ok") {} }
    }
}
