import Foundation
import Observation
import FadioFeatures

/// Les destinations venues de l'extérieur (liens, actions rapides, intents), en attente
/// que l'app soit prête (connecté, onboarding fait). `SurfacesDomain` les applique.
@MainActor
@Observable
final class SurfaceInbox {
    static let shared = SurfaceInbox()

    /// Une destination et son origine : une URL (n'importe quelle app peut l'ouvrir) ne crée jamais rien.
    struct Request: Equatable {
        let link: DeepLink
        let fromURL: Bool
    }

    /// La dernière destination demandée et pas encore appliquée.
    private(set) var pending: Request?
    private var lastReceived: (link: DeepLink, at: Date)?

    /// Une destination venue d'une action de l'utilisateur dans le système (action rapide, intent, widget).
    func receive(_ link: DeepLink) {
        receive(Request(link: link, fromURL: false))
    }

    private func receive(_ request: Request) {
        // Un même lien peut arriver deux fois (lancement à froid puis `onOpenURL`) : on n'en garde qu'un.
        if let last = lastReceived, last.link == request.link, Date().timeIntervalSince(last.at) < 2 { return }
        lastReceived = (request.link, Date())
        pending = request
    }

    @discardableResult
    func receive(url: URL) -> Bool {
        guard let link = DeepLink(url: url) else { return false }
        receive(Request(link: link, fromURL: true))
        return true
    }

    @discardableResult
    func receive(shortcutType: String) -> Bool {
        guard let action = QuickAction(type: shortcutType) else { return false }
        receive(action.link)
        return true
    }

    /// Rend la destination en attente et l'efface.
    func take() -> Request? {
        defer { pending = nil }
        return pending
    }
}
