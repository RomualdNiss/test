import SwiftUI
import FadioFeatures

// Points d'entrée du domaine Réglages et Santé (agent « Settings »). Contrat avec la coquille : ne pas renommer.

struct SettingsSheetView: View {
    let route: SettingsSheet

    var body: some View {
        switch route {
        case .settings: SettingsView()
        default: PlaceholderView(symbol: "gearshape")
        }
    }
}

/// Posé à la racine connectée : synchronisation Apple Santé, etc.
struct SettingsDomain: ViewModifier {
    func body(content: Content) -> some View { content }
}
