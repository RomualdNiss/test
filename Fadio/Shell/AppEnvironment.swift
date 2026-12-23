import SwiftUI
import FadioFeatures

/// Ce que l'app glisse dans l'environnement SwiftUI : le contexte de lecture et d'écriture du compte connecté.
/// Le routeur (`AppRouter`) et l'état global (`AppModel`) y sont aussi, via `.environment(_:)`.
private struct FadioContextKey: EnvironmentKey {
    /// Valeur par défaut : un contexte sans serveur, pour les aperçus.
    static let defaultValue = FadioContext.stub()
}

extension EnvironmentValues {
    var fadioContext: FadioContext {
        get { self[FadioContextKey.self] }
        set { self[FadioContextKey.self] = newValue }
    }
}

/// Les écritures des écrans passent par la file de l'utilisateur, tenue par `AppModel`.
struct AppWriter: WriteQueueing {
    let model: AppModel

    func enqueue(_ request: APIRequest, label: String?, produces: PendingWrite.Produces?) async throws -> PendingWrite {
        try await model.enqueue(request, label: label, produces: produces)
    }

    func pendingIDs() async -> Set<UUID> { await model.pendingWriteIDs() }
}

/// Le fuseau du profil, lisible hors du fil principal (il définit « aujourd'hui »).
final class TimeZoneBox: @unchecked Sendable {
    private let lock = NSLock()
    private var zone: TimeZone = .current

    var value: TimeZone {
        get { lock.withLock { zone } }
        set { lock.withLock { zone = newValue } }
    }
}
