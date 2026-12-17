import SwiftUI
import FadioFeatures

// Points d'entrée du domaine Toi (agent « You »). Contrat avec la coquille : ne pas renommer.

/// Onglet Toi.
struct YouScreen: View {
    var body: some View { PlaceholderView(symbol: "person.crop.circle") }
}

struct YouSheetView: View {
    let route: YouSheet
    var body: some View { PlaceholderView(symbol: "person.2") }
}

struct YouDomain: ViewModifier {
    func body(content: Content) -> some View { content }
}
