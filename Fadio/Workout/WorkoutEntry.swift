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

/// La séance réduite, au-dessus de la barre Fadio : nom, chrono, repos restant. Un appui la rouvre.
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
                        .foregroundStyle(Color.accentColor)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 0) {
                        Text(verbatim: center.engine?.current?.exercise.name ?? state.name ?? String(localized: "workout.defaultName"))
                            .font(.subheadline.weight(.semibold))
                            .lineLimit(1)
                        TimelineView(.periodic(from: .now, by: 1)) { context in
                            Text(verbatim: WorkoutText.clock(state.elapsed(at: context.date)))
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                    }
                    Spacer(minLength: 8)
                    if let rest = state.rest, !state.isPaused, rest.endsAt > .now {
                        Label {
                            Text(timerInterval: Date.now...rest.endsAt, countsDown: true)
                                .monospacedDigit()
                        } icon: {
                            Image(systemName: "timer")
                        }
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(Color("Sky"))
                    }
                    Image(systemName: "chevron.up")
                        .font(.caption.weight(.bold))
                        .accessibilityHidden(true)
                }
                .padding(.horizontal, 14)
                .frame(minHeight: 52)
                .background(.thinMaterial, in: Capsule())
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .combine)
            .accessibilityLabel(Text("workout.capsule.label \(state.name ?? String(localized: "workout.defaultName"))"))
            .accessibilityHint(Text("workout.capsule.hint"))
        } else if let engine = center.engine, engine.phase != .starting {
            // La séance a été terminée ou abandonnée ailleurs : on referme.
            Color.clear.frame(height: 0)
                .task { router.endWorkout() }
        } else {
            ProgressView()
                .frame(maxWidth: .infinity, minHeight: 52)
                .background(.thinMaterial, in: Capsule())
                .onTapGesture { router.expandWorkout() }
        }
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
