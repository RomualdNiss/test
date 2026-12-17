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
    @ScaledMetric(relativeTo: .largeTitle) private var iconSize: CGFloat = 64

    var body: some View {
        NavigationStack {
            Group {
                if let model {
                    content(model)
                } else {
                    LoadingStateView()
                }
            }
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
            VStack(spacing: 24) {
                VStack(spacing: 8) {
                    Image(systemName: "flag.checkered.circle.fill")
                        .font(.system(size: iconSize))
                        .foregroundStyle(Color("Success"))
                        .scaleEffect(appeared || reduceMotion ? 1 : 0.6)
                        .accessibilityHidden(true)
                    Text("workout.summary.title")
                        .font(.largeTitle.weight(.bold))
                    if let name = model.name {
                        Text(verbatim: name)
                            .font(.title3)
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(.top, 24)
                .onAppear {
                    if reduceMotion { appeared = true } else { withAnimation(.spring(duration: 0.5)) { appeared = true } }
                }

                if let totals = model.totals {
                    TotalsGrid(totals: totals, duration: model.duration(now: context.now()))
                        .padding(.horizontal)
                }

                VStack(alignment: .leading, spacing: 12) {
                    Text("workout.summary.records")
                        .font(.headline)
                    if model.isWaitingForSync {
                        Label("workout.summary.waitingSync", systemImage: "icloud.and.arrow.up")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    } else if model.isLoading && model.records.isEmpty {
                        ProgressView()
                    } else if model.records.isEmpty {
                        Text("workout.summary.noRecords")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(model.records) { record in
                            HStack {
                                Image(systemName: "trophy.fill")
                                    .foregroundStyle(Color("Coral"))
                                    .accessibilityHidden(true)
                                Text(verbatim: record.exerciseName ?? String(localized: "workout.record.generic"))
                                Spacer()
                                Text(verbatim: recordValue(record))
                                    .font(.body.weight(.semibold).monospacedDigit())
                            }
                            .accessibilityElement(children: .combine)
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding()
                .background(Color("Surface"), in: RoundedRectangle(cornerRadius: 16))
                .padding(.horizontal)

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
                            .frame(maxWidth: .infinity, minHeight: 50)
                    }
                    .buttonStyle(.borderedProminent)
                    .padding(.horizontal)
                }
            }
            .padding(.bottom, 32)
        }
        .background(Color("Background"))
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
