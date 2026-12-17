import AppIntents
import SwiftUI
import WidgetKit

/// Centre de contrôle (iOS 18) : ajouter 250 ml d'eau.
@available(iOS 18.0, *)
struct WaterControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "control.water") {
            ControlWidgetButton(action: SurfaceAddWaterIntent(milliliters: 250)) {
                Label("surfaces.control.water", systemImage: "drop.fill")
            }
        }
        .displayName("surfaces.control.water.name")
        .description("surfaces.control.water.description")
    }
}

/// Centre de contrôle (iOS 18) : démarrer ou reprendre la séance (ouvre l'app).
@available(iOS 18.0, *)
struct WorkoutControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "control.workout") {
            ControlWidgetButton(action: SurfaceStartWorkoutIntent()) {
                Label("surfaces.control.workout", systemImage: "dumbbell.fill")
            }
        }
        .displayName("surfaces.control.workout.name")
        .description("surfaces.control.workout.description")
    }
}
