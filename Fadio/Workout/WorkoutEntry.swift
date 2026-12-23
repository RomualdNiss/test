import SwiftUI
import FadioFeatures

// Points d'entrée du domaine Séance (agent « Workout »). Contrat avec la coquille : ne pas renommer.
// `LiveWorkoutScreen(start:)` est dans LiveWorkoutScreen.swift.

struct WorkoutSheetView: View {
    let route: WorkoutSheet
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            WorkoutRouteView(route: route)
                .navigationDestination(for: WorkoutSheet.self) { WorkoutRouteView(route: $0) }
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("action.done") { dismiss() }
                    }
                }
        }
    }
}

/// L'écran d'une route de feuille (aussi utilisé pour la navigation à l'intérieur de la feuille).
struct WorkoutRouteView: View {
    let route: WorkoutSheet

    var body: some View {
        switch route {
        case .programs:
            ProgramsView()
        case .routine(let id):
            RoutineView(routineId: id)
        case .exerciseCatalog:
            ExerciseCatalogView(mode: .browse)
        case .exerciseProgress(let exerciseId, let name):
            ExerciseProgressView(exerciseId: exerciseId, name: name)
        case .history:
            WorkoutHistoryView()
        case .session(let id):
            WorkoutSessionDetailView(sessionId: id)
        case .schedule(let routineId):
            ScheduleView(routineId: routineId)
        case .exercise(let exerciseId, let name):
            ExerciseDetailView(exerciseId: exerciseId, name: name)
        case .progression:
            ProgressionOverviewView()
        case .trainingLoad:
            TrainingLoadView()
        case .plates(let weightKg):
            PlateCalculatorView(initialWeightKg: weightKg)
        case .warmup(let weightKg):
            WarmupView(initialWeightKg: weightKg)
        case .express:
            ExpressWorkoutView()
        case .duo:
            DuoWorkoutView()
        }
    }
}

struct WorkoutFullScreenView: View {
    let route: WorkoutFullScreen

    var body: some View {
        switch route {
        case .summary(let sessionId):
            WorkoutSummaryView(sessionId: sessionId)
        }
    }
}

/// La séance réduite, dans l'accessoire de la barre d'onglets (`tabViewBottomAccessory`) : nom, chrono,
/// repos restant. Le fond est celui de l'accessoire (Liquid Glass) : pas de capsule à nous. Un appui la rouvre.
struct LiveWorkoutCapsule: View {
    @Environment(AppRouter.self) private var router
    @State private var center = WorkoutCenter.shared

    private static func statusSymbol(paused: Bool) -> String {
        paused ? "pause.circle.fill" : "figure.strengthtraining.traditional"
    }

    var body: some View {
        if let state = center.engine?.state {
            Button {
                router.expandWorkout()
            } label: {
                HStack(spacing: 10) {
                    Image(systemName: Self.statusSymbol(paused: state.isPaused))
                        .font(.title3)
                        .foregroundStyle(Color.fadioViolet)
                        .accessibilityHidden(true)
                    TimelineView(.periodic(from: .now, by: 1)) { context in
                        HStack(spacing: 10) {
                            VStack(alignment: .leading, spacing: 0) {
                                Text(verbatim: center.engine?.current?.exercise.name ?? state.name ?? String(localized: "workout.defaultName"))
                                    .font(.subheadline.weight(.semibold))
                                    .lineLimit(1)
                                Text(verbatim: WorkoutText.clock(state.elapsed(at: context.date)))
                                    .font(.caption.monospacedDigit())
                                    .foregroundStyle(.secondary)
                            }
                            Spacer(minLength: 8)
                            // Le repos n'apparaît que tant qu'il court (la vue se réévalue chaque seconde).
                            if let rest = state.rest, !state.isPaused, rest.endsAt > context.date {
                                Label {
                                    Text(timerInterval: context.date...rest.endsAt, countsDown: true)
                                        .monospacedDigit()
                                } icon: {
                                    Image(systemName: "timer")
                                }
                                .font(.subheadline.weight(.bold))
                                .foregroundStyle(Color("Sky"))
                            } else if let cardio = state.cardio {
                                Label {
                                    Text(verbatim: WorkoutText.clock(cardio.elapsed(at: context.date).rounded(.down))).monospacedDigit()
                                } icon: {
                                    Image(systemName: "figure.run")
                                }
                                .font(.subheadline.weight(.bold))
                                .foregroundStyle(Color.fadioVioletText)
                            }
                        }
                    }
                    Image(systemName: "chevron.up")
                        .font(.caption.weight(.bold))
                        .accessibilityHidden(true)
                }
                .padding(.horizontal, 14)
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text("workout.capsule.label \(state.name ?? String(localized: "workout.defaultName"))"))
            .accessibilityValue(capsuleValue(state))
            .accessibilityHint(Text("workout.capsule.hint"))
            .accessibilityAddTraits(.isButton)
        } else if let engine = center.engine, engine.phase != .starting {
            // La séance a été terminée ou abandonnée ailleurs : on referme.
            Color.clear.frame(height: 0)
                .task { router.endWorkout() }
        } else {
            Button {
                router.expandWorkout()
            } label: {
                ProgressView()
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text("workout.capsule.hint"))
        }
    }

    /// Pour VoiceOver : la durée, puis le repos restant s'il y en a un (lus au moment du focus).
    private func capsuleValue(_ state: LiveWorkoutState) -> Text {
        let now = Date.now
        let elapsed = Text("workout.elapsed \(WorkoutText.duration(state.elapsed(at: now)))")
        guard let rest = state.rest, !state.isPaused, rest.endsAt > now else { return elapsed }
        return elapsed + Text(verbatim: ", ") + Text("workout.capsule.rest \(WorkoutText.duration(rest.remaining(at: now)))")
    }
}

/// Posé à la racine connectée : crée le moteur du compte, propose de reprendre une séance gardée,
/// vérifie la séance après chaque synchronisation.
struct WorkoutDomain: ViewModifier {
    @Environment(AppModel.self) private var app
    @State private var center = WorkoutCenter.shared

    func body(content: Content) -> some View {
        content
            .task(id: app.phase) { await center.configure(model: app) }
            .task(id: app.syncGeneration) { await center.engine?.reconcileIfNeeded() }
            .alert("workout.resume.title", isPresented: resumeBinding, presenting: center.pendingResume) { state in
                Button("workout.resume.action") {
                    center.pendingResume = nil
                    app.router.startWorkout(.resume(sessionId: state.sessionId))
                }
                Button("workout.resume.later", role: .cancel) {
                    center.pendingResume = nil
                    app.router.startWorkout(.resume(sessionId: state.sessionId))
                    app.router.minimizeWorkout()
                }
            } message: { state in
                Text("workout.resume.message \(state.name ?? String(localized: "workout.defaultName")) \(state.completedSets)")
            }
    }

    private var resumeBinding: Binding<Bool> {
        Binding(get: { center.pendingResume != nil && app.router.liveWorkout == nil },
                set: { if !$0 { center.pendingResume = nil } })
    }
}
