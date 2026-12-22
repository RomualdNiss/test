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

/// Centre de contrôle, écran verrouillé, bouton Action : ouvrir le viseur (code-barres ou assiette).
@available(iOS 18.0, *)
struct ScannerControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "control.scanner") {
            ControlWidgetButton(action: SurfaceOpenCameraIntent()) {
                Label("surfaces.control.scanner", systemImage: "barcode.viewfinder")
            }
        }
        .displayName("surfaces.control.scanner.name")
        .description("surfaces.control.scanner.description")
    }
}

/// Centre de contrôle, écran verrouillé, bouton Action : ajouter un repas.
@available(iOS 18.0, *)
struct MealControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "control.meal") {
            ControlWidgetButton(action: SurfaceOpenMealIntent()) {
                Label("surfaces.control.meal", systemImage: "fork.knife")
            }
        }
        .displayName("surfaces.control.meal.name")
        .description("surfaces.control.meal.description")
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
