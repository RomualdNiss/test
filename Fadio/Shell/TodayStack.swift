import SwiftUI
import FadioFeatures

/// La pile d'Aujourd'hui. Le profil y est poussé comme une **valeur**, comme tout ce qu'on ouvre depuis lui
/// (Connexions, badges, amis…). Auparavant poussé par un booléen (`navigationDestination(isPresented:)`),
/// il restait au-dessus des écrans ouverts par valeur : un appui sur « Connexions » semblait ramener au
/// profil. Le routeur garde le booléen `isProfileShown` (liens profonds, actions rapides) ; cette vue le
/// traduit en chemin, et le remet à faux quand on revient à Aujourd'hui.
struct TodayStack: View {
    @Environment(AppRouter.self) private var router
    @State private var path = NavigationPath()

    var body: some View {
        NavigationStack(path: $path) {
            TodayScreen()
                .navigationDestination(for: TodayStackRoute.self) { route in
                    switch route {
                    case .profile: YouScreen()
                    }
                }
                .navigationDestination(for: YouSheet.self) { route in
                    YouRouteContent(route: route)
                }
        }
        .environment(\.openYouRoute, OpenYouRoute { path.append($0) })
        .safeAreaInset(edge: .top, spacing: 0) { SyncInset() }
        .onAppear { follow(router.isProfileShown) }
        .onChange(of: router.isProfileShown) { _, shown in follow(shown) }
        .onChange(of: path.count) { _, count in
            if count == 0, router.isProfileShown { router.isProfileShown = false }
        }
    }

    private func follow(_ shown: Bool) {
        if shown, path.isEmpty {
            path.append(TodayStackRoute.profile)
        } else if !shown, !path.isEmpty {
            path = NavigationPath()
        }
    }
}

/// Ce que la pile d'Aujourd'hui pousse elle-même (le reste vient des domaines : `YouSheet`…).
enum TodayStackRoute: Hashable {
    case profile
}
