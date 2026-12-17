import SwiftUI

@main
struct FadioApp: App {
    /// Actions rapides, lien de lancement et intents (widgets, Siri) dès le démarrage.
    @UIApplicationDelegateAdaptor(FadioAppDelegate.self) private var appDelegate
    /// Créé une seule fois : il porte la session et la file d'écritures.
    @State private var model: AppModel?
    private let missingKeys: [String]

    init() {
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
            } else {
                MissingConfigView(keys: missingKeys)
            }
        }
    }
}
