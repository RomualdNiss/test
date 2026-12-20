import SwiftUI
import FadioFeatures

/// Le bilan d'une séance terminée : durée, totaux, records (ceux du serveur), partage.
struct WorkoutSummaryView: View {
    let sessionId: String

    @Environment(\.fadioContext) private var context
    @Environment(AppModel.self) private var app
    @Environment(AppRouter.self) private var router
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var model: WorkoutSummaryModel?
    @State private var appeared = false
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
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("action.done") { close() }
                }
            }
        }
        .task(id: app.syncGeneration) {
            if model == nil {
                let center = WorkoutCenter.shared
                let local = center.engine?.lastFinished?.sessionId == sessionId ? center.engine?.lastFinished : nil
                model = WorkoutSummaryModel(context: context, sessionId: sessionId, local: local, resolver: center.resolver)
            }
            await model?.load()
        }
    }

    @ViewBuilder
    private func content(_ model: WorkoutSummaryModel) -> some View {
        ScrollView {
            VStack(spacing: FadioSpacing.l) {
                // Le moment de célébration (DA : pose Celebrate, plus grande que dans les écrans de données).
                VStack(spacing: FadioSpacing.xs) {
                    if !dynamicTypeSize.isAccessibilitySize {
                        MascotView(pose: .celebrate, size: min(heroSize, 180))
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
                .padding(.top, FadioSpacing.m)
                .onAppear {
                    guard !appeared else { return }
                    Haptics.success()
                    if reduceMotion { appeared = true } else { withAnimation(.bouncy(duration: 0.6)) { appeared = true } }
                }

                if let totals = model.totals {
                    TotalsGrid(totals: totals, duration: model.duration(now: context.now()))
                }

                recordsSection(model)

                if !model.isWaitingForSync {
                    Button {
                        let id = model.session?.id ?? sessionId
                        close()
                        Task {
                            // Laisse le plein écran se fermer avant d'ouvrir la feuille de partage.
                            try? await Task.sleep(for: .milliseconds(500))
                            router.present(.you(.shareWorkout(sessionId: id)))
                        }
                    } label: {
                        Label("workout.summary.share", systemImage: "square.and.arrow.up")
                    }
                    .buttonStyle(.fadioPrimary)
                }
                Button {
                    close()
                } label: {
                    Text("action.done")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.fadioSecondaryWide)
            }
            .padding(.horizontal)
            .padding(.bottom, FadioSpacing.xxl)
        }
        .background(Color.fadioBackground)
    }

    @ViewBuilder
    private func recordsSection(_ model: WorkoutSummaryModel) -> some View {
        if model.isWaitingForSync {
            FadioCard {
                FadioSectionHeader("workout.summary.records")
                Label("workout.summary.waitingSync", systemImage: "icloud.and.arrow.up")
                    .font(.subheadline)
                    .foregroundStyle(Color.fadioInk2)
            }
        } else if model.isLoading && model.records.isEmpty {
            FadioCard {
                FadioSectionHeader("workout.summary.records")
                ProgressView()
                    .frame(maxWidth: .infinity, minHeight: 44)
            }
        } else if model.records.isEmpty {
            FadioCard {
                FadioSectionHeader("workout.summary.records")
                Text("workout.summary.noRecords")
                    .font(.subheadline)
                    .foregroundStyle(Color.fadioInk2)
            }
        } else {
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
        }
    }

    private func subtitle(_ model: WorkoutSummaryModel) -> String? {
        var parts: [String] = []
        if let name = model.name, !name.isEmpty { parts.append(name) }
        if let day = model.session?.entryDay { parts.append(WorkoutText.day(day)) }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    private func recordValue(_ record: PersonalRecord) -> String {
        if let weight = record.weightKg, let reps = record.reps { return WorkoutText.setLine(weightKg: weight, reps: reps) }
        if let e1rm = record.estimatedOneRepMaxKg { return Format.kg(e1rm) }
        if let value = record.value { return Format.kg(value) }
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
                    .background(
                        LinearGradient(colors: [Color.fadioAmber, Color.fadioCoral], startPoint: .topLeading, endPoint: .bottomTrailing),
                        in: Circle())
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
