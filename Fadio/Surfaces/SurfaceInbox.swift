import Foundation
import Observation
import FadioFeatures

/// Les destinations venues de l'extérieur (liens, actions rapides, intents), en attente
/// que l'app soit prête (connecté, onboarding fait). `SurfacesDomain` les applique.
@MainActor
@Observable
final class SurfaceInbox {
    static let shared = SurfaceInbox()

    /// La dernière destination demandée et pas encore appliquée.
    private(set) var pending: DeepLink?
    private var lastReceived: (link: DeepLink, at: Date)?

    func receive(_ link: DeepLink) {
        // Un même lien peut arriver deux fois (lancement à froid puis `onOpenURL`) : on n'en garde qu'un.
        if let last = lastReceived, last.link == link, Date().timeIntervalSince(last.at) < 2 { return }
        lastReceived = (link, Date())
        pending = link
    }

    @discardableResult
    func receive(url: URL) -> Bool {
        guard let link = DeepLink(url: url) else { return false }
        receive(link)
        return true
    }

    @discardableResult
    func receive(shortcutType: String) -> Bool {
        guard let action = QuickAction(type: shortcutType) else { return false }
        receive(action.link)
        return true
    }

    /// Rend la destination en attente et l'efface.
    func take() -> DeepLink? {
        defer { pending = nil }
        return pending
    }
}
