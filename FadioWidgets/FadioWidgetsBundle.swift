import SwiftUI
import WidgetKit

/// L'extension : widgets Aujourd'hui, Eau et écran verrouillé, Live Activity de séance, commandes du Centre de contrôle.
@main
struct FadioWidgetsBundle: WidgetBundle {
    var body: some Widget {
        TodayWidget()
        WaterWidget()
        LockScreenWidget()
        WorkoutLiveActivity()
        if #available(iOS 18.0, *) {
            WaterControl()
            WorkoutControl()
        }
    }
}
