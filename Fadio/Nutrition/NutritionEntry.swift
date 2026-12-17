import SwiftUI
import FadioFeatures

// Points d'entrée du domaine Nutrition (agent « Nutrition »). Contrat avec la coquille : ne pas renommer.

struct NutritionSheetView: View {
    let route: NutritionSheet
    var body: some View { PlaceholderView(symbol: "fork.knife") }
}

struct NutritionFullScreenView: View {
    let route: NutritionFullScreen
    var body: some View { PlaceholderView(symbol: "camera") }
}

struct NutritionDomain: ViewModifier {
    func body(content: Content) -> some View { content }
}
