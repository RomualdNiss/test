import SwiftUI

/// Aiguille vers le bon écran selon la phase de l'app.
struct RootView: View {
    let model: AppModel
    /// L'animation d'ouverture, par-dessus l'app : une fois par lancement.
    @State private var showsLaunch: Bool
    @State private var openedAt = Date.now

    init(model: AppModel) {
        self.model = model
        _showsLaunch = State(initialValue: model.phase == .launching)
    }

    var body: some View {
        ZStack {
            content
            if showsLaunch {
                LaunchView()
                    .transition(.opacity.combined(with: .scale(scale: 1.12)))
                    .zIndex(1)
            }
        }
        .task(id: model.phase) { await leaveLaunch() }
    }

    /// L'app est prête : on laisse finir le saut en cours, puis on découvre l'écran.
    private func leaveLaunch() async {
        guard showsLaunch, model.phase != .launching else { return }
        let left = LaunchView.minimumDuration - Date.now.timeIntervalSince(openedAt)
        if left > 0 { try? await Task.sleep(for: .seconds(left)) }
        guard !Task.isCancelled else { return }
        withAnimation(.easeOut(duration: 0.3)) { showsLaunch = false }
    }

    private var content: some View {
        Group {
            switch model.phase {
            case .launching:
                Color.fadioBackground.ignoresSafeArea()
            case .signedOut:
                SignInView()
            case .onboarding:
                OnboardingView()
            case .ready:
                HealthOfferGate(app: model) {
                    NotificationOfferGate(app: model) { MainShell() }
                }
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
