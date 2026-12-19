import SwiftUI
import FadioFeatures

// Points d'entrée du domaine Social (lot 5). Contrat avec la coquille : ne pas renommer.

/// Une feuille du domaine Social, avec sa propre pile de navigation.
struct SocialSheetView: View {
    let route: SocialSheet

    var body: some View {
        NavigationStack {
            switch route {
            case .challenges:
                ContentUnavailableView("shell.placeholder", systemImage: "flag.checkered")
            }
        }
    }
}
