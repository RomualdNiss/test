import SwiftUI

/// Aiguille vers le bon écran selon la phase de l'app.
struct RootView: View {
    let model: AppModel

    var body: some View {
        Group {
            switch model.phase {
            case .launching:
                LoadingStateView()
            case .signedOut:
                SignInView()
            case .onboarding:
                OnboardingView()
            case .ready:
                MainShell()
            case .blocked(let message):
                ErrorStateView(message: message) { await model.route() }
            }
        }
        .environment(model)
        // Police arrondie partout, sauf sur la coquille : `MainShell` la pose sur le contenu des onglets
        // et ses présentations, pour que la barre d'onglets garde la police système (libellés moins larges,
        // la pastille de l'onglet choisi ne déborde plus).
        .fontDesign(model.phase == .ready ? nil : Font.Design.rounded)
        .tint(Color("AccentColor"))
        .task { await model.start() }
        .animation(.default, value: model.phase)
    }
}
