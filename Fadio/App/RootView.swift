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
        .fontDesign(.rounded)
        .tint(Color("AccentColor"))
        .task { await model.start() }
        .animation(.default, value: model.phase)
    }
}
