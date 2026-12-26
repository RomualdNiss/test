import SwiftUI

@main
struct FadioApp: App {
    /// Actions rapides, lien de lancement et intents (widgets, Siri) dès le démarrage.
    @UIApplicationDelegateAdaptor(FadioAppDelegate.self) private var appDelegate
    /// Créé une seule fois : il porte la session et la file d'écritures.
    @State private var model: AppModel?
    private let missingKeys: [String]
    /// Mode démo : apparence forcée (`-FadioDemoDark`), pour les captures.
    private var demoScheme: ColorScheme? = nil

    init() {
        #if DEBUG
        // Mode démo (captures d'écran de la CI) : faux serveur local, aucun compte, aucun envoi.
        if ProcessInfo.processInfo.arguments.contains("-FadioDemo") {
            let arguments = ProcessInfo.processInfo.arguments
            let model = AppModel(config: .demo)
            model.startDemo(onboarding: arguments.contains("-FadioDemoOnboarding"))
            _model = State(initialValue: model)
            missingKeys = []
            demoScheme = arguments.contains("-FadioDemoDark") ? .dark : .light
            // `-FadioDemoLink fadiotest://…` : ouvre un écran au lancement, comme un lien profond.
            if let index = arguments.firstIndex(of: "-FadioDemoLink"), arguments.indices.contains(index + 1),
               let url = URL(string: arguments[index + 1]) {
                _ = SurfaceInbox.shared.receive(url: url)
            }
            return
        }
        #endif
        switch AppConfig.fromMainBundle() {
        case .success(let config):
            _model = State(initialValue: AppModel(config: config))
            missingKeys = []
        case .failure(.missing(let keys)):
            missingKeys = keys
        }
    }

    var body: some Scene {
        WindowGroup {
            if let model {
                RootView(model: model)
                    .preferredColorScheme(demoScheme)
                    // Réglages › Apparence (hors démo, dont les captures forcent leur apparence).
                    .modifier(AppearanceApplier(enabled: demoScheme == nil))
            } else {
                MissingConfigView(keys: missingKeys)
            }
        }
    }
}
