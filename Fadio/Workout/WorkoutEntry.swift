import SwiftUI
import FadioFeatures

// Points d'entrée du domaine Séance (agent « Workout »). Contrat avec la coquille : ne pas renommer.

struct WorkoutSheetView: View {
    let route: WorkoutSheet
    var body: some View { PlaceholderView(symbol: "dumbbell") }
}

struct WorkoutFullScreenView: View {
    let route: WorkoutFullScreen
    var body: some View { PlaceholderView(symbol: "flag.checkered") }
}

/// La séance en direct, en plein écran.
struct LiveWorkoutScreen: View {
    let start: WorkoutStart
    var body: some View { PlaceholderView(symbol: "dumbbell") }
}

/// La séance réduite, au-dessus de la barre Fadio.
struct LiveWorkoutCapsule: View {
    var body: some View { EmptyView() }
}

struct WorkoutDomain: ViewModifier {
    func body(content: Content) -> some View { content }
}
