import SwiftUI
import UIKit
import FadioFeatures

/// Applique l'apparence choisie (Réglages › Apparence) à toutes les fenêtres de l'app, feuilles comprises.
/// Par la fenêtre plutôt que `preferredColorScheme` : revenir à « Système » doit relâcher le thème forcé
/// tout de suite, ce que `preferredColorScheme(nil)` ne fait pas toujours.
struct AppearanceApplier: ViewModifier {
    /// Faux en mode démo : les captures forcent leur apparence (`-FadioDemoDark`).
    let enabled: Bool
    @AppStorage(AppearancePreference.storageKey) private var stored = AppearancePreference.initial.rawValue
    @Environment(\.scenePhase) private var scenePhase

    func body(content: Content) -> some View {
        content
            .onAppear(perform: apply)
            .onChange(of: stored) { apply() }
            .onChange(of: scenePhase) { apply() }
    }

    private func apply() {
        guard enabled else { return }
        let style: UIUserInterfaceStyle
        switch AppearancePreference(stored: stored) {
        case .light: style = .light
        case .dark: style = .dark
        case .system: style = .unspecified
        }
        for scene in UIApplication.shared.connectedScenes {
            guard let windowScene = scene as? UIWindowScene else { continue }
            for window in windowScene.windows where window.overrideUserInterfaceStyle != style {
                window.overrideUserInterfaceStyle = style
            }
        }
    }
}
