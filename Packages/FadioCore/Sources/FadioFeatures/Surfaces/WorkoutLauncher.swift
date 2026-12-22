import Foundation

/// Choisit comment démarrer une séance depuis une surface (widget, action rapide, Siri) :
/// reprendre celle en cours, sinon lancer celle prévue aujourd'hui, sinon le prochain jour du programme
/// (celui que proposent l'onglet Sport et le widget), sinon une séance libre.
public enum WorkoutLauncher {
    public enum Choice: Equatable, Sendable {
        case start(WorkoutStart)
        /// Rien à reprendre (pour `resumeWorkout` sans séance en cours).
        case nothingToResume
    }

    /// `resumeOnly` : ne jamais démarrer de nouvelle séance.
    public static func choose(context: FadioContext, resumeOnly: Bool = false) async -> Choice {
        if let live = await firstSession(context: context, status: .inProgress, date: nil) {
            return .start(.resume(sessionId: live.id))
        }
        if resumeOnly { return .nothingToResume }
        if let planned = await firstSession(context: context, status: .planned, date: context.today) {
            return .start(.planned(sessionId: planned.id))
        }
        if case .nextRoutineDay(let routine, let day) = await NextWorkoutLoader.load(context: context)?.training {
            return .start(.routineDay(routineId: routine.id, dayId: day.id, name: day.name ?? routine.name ?? ""))
        }
        return .start(.empty(name: nil))
    }

    /// La première séance au statut voulu ; nil hors ligne ou si l'API n'en a pas.
    /// Le statut est revérifié ici, au cas où le serveur ignorerait le filtre.
    private static func firstSession(context: FadioContext, status: WorkoutStatus, date: DayKey?) async -> WorkoutSession? {
        let query = WorkoutSessionQuery(view: .summary, status: status, date: date, limit: 5)
        guard let page: Fresh<WorkoutSessionPage> = try? await context.reader.fetch(Endpoints.workoutSessions(query)) else {
            return nil
        }
        // Une valeur du cache (hors ligne) peut être périmée : on ne reprend pas une séance sur cette base.
        if page.isStale && status == .inProgress { return nil }
        return page.value.sessions.first { session in
            guard session.statusValue == status else { return false }
            guard let date, let entryDate = session.entryDate else { return true }
            return entryDate.hasPrefix(date.rawValue)
        }
    }
}
