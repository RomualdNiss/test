import SwiftUI
import WidgetKit

/// L'extension : widgets de l'écran d'accueil et de l'écran verrouillé, activités en direct (séance, jeûne),
/// commandes du Centre de contrôle. En trois lots : un lot n'accepte que dix éléments.
@main
struct FadioWidgetsBundle: WidgetBundle {
    var body: some Widget {
        HomeWidgets().body
        LiveActivities().body
        Controls().body
    }
}

private struct HomeWidgets: WidgetBundle {
    var body: some Widget {
        TodayWidget()
        WorkoutWidget()
        CaloriesWidget()
        MacrosWidget()
        WaterWidget()
        QuickMealsWidget()
        FastingWidget()
        WeightWidget()
        SportWeekWidget()
        LockScreenWidget()
    }
}

private struct LiveActivities: WidgetBundle {
    var body: some Widget {
        WorkoutLiveActivity()
        FastingLiveActivity()
    }
}

private struct Controls: WidgetBundle {
    var body: some Widget {
        WaterControl()
        MealControl()
        ScannerControl()
        WorkoutControl()
    }
}
