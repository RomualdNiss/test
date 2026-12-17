import Foundation
import Observation

public enum AppTab: String, CaseIterable, Hashable, Sendable {
    case today, week, you
}

/// Une feuille (sheet). Chaque domaine possède son enum ; les autres n'en utilisent que les cas d'entrée.
public enum SheetRoute: Hashable, Identifiable, Sendable {
    case today(TodaySheet)
    case nutrition(NutritionSheet)
    case workout(WorkoutSheet)
    case you(YouSheet)
    case settings(SettingsSheet)

    public var id: Self { self }
}

/// Un écran plein écran (hors séance en direct, qui a son propre emplacement).
public enum FullScreenRoute: Hashable, Identifiable, Sendable {
    case today(TodayFullScreen)
    case nutrition(NutritionFullScreen)
    case workout(WorkoutFullScreen)

    public var id: Self { self }
}

/// La navigation de l'app : onglet, feuille, plein écran et séance en direct (plein écran ou capsule).
@MainActor
@Observable
public final class AppRouter {
    public var tab: AppTab = .today
    public var sheet: SheetRoute?
    public var fullScreen: FullScreenRoute?
    /// La séance en direct, s'il y en a une.
    public private(set) var liveWorkout: WorkoutStart?
    /// La séance continue, réduite en capsule au-dessus de la barre d'onglets.
    public private(set) var isLiveWorkoutMinimized = false

    public init() {}

    public func present(_ route: SheetRoute) {
        fullScreen = nil
        sheet = route
    }

    public func present(_ route: FullScreenRoute) {
        sheet = nil
        fullScreen = route
    }

    public func dismissSheet() { sheet = nil }
    public func dismissFullScreen() { fullScreen = nil }

    public func show(_ tab: AppTab) {
        sheet = nil
        self.tab = tab
    }

    /// Démarre (ou reprend) une séance : elle prend tout l'écran.
    public func startWorkout(_ start: WorkoutStart) {
        sheet = nil
        fullScreen = nil
        liveWorkout = start
        isLiveWorkoutMinimized = false
    }

    public func minimizeWorkout() {
        guard liveWorkout != nil else { return }
        isLiveWorkoutMinimized = true
    }

    public func expandWorkout() {
        guard liveWorkout != nil else { return }
        sheet = nil
        isLiveWorkoutMinimized = false
    }

    /// La séance est terminée ou abandonnée.
    public func endWorkout() {
        liveWorkout = nil
        isLiveWorkoutMinimized = false
    }

    /// La séance à montrer en plein écran (nil quand elle est réduite).
    public var expandedWorkout: WorkoutStart? {
        isLiveWorkoutMinimized ? nil : liveWorkout
    }
}
