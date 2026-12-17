import Foundation
import Observation

/// Intégrations du compte : état serveur (Apple Santé, et Garmin / MyFitnessPal seulement si le serveur les annonce),
/// jeton du pont Apple Santé (montré une fois, jamais gardé) et connexions ChatGPT.
/// Ce sont des réglages de compte faits en ligne : le résultat s'affiche tout de suite.
@MainActor
@Observable
public final class IntegrationsModel {
    public private(set) var status: Loadable<IntegrationsStatus> = .idle
    public private(set) var connections: Loadable<[ChatGPTConnection]> = .idle
    /// Le jeton du pont qui vient d'être créé : à montrer une seule fois, puis `forgetBridgeToken()`.
    public private(set) var revealedBridgeToken: String?
    public private(set) var revealedWebhookURL: URL?
    /// Le fournisseur ou la connexion en cours de traitement.
    public private(set) var busy: String?
    public private(set) var lastError: APIError?

    public init() {}

    public func load(using reader: CachingReader) async {
        async let s: Void = loadStatus(using: reader)
        async let c: Void = loadConnections(using: reader)
        _ = await (s, c)
    }

    public func loadStatus(using reader: CachingReader) async {
        status.startLoading()
        status = await reader.load(Endpoints.integrations(), previous: status)
    }

    public func loadConnections(using reader: CachingReader) async {
        connections.startLoading()
        let list: Loadable<LooseList<ChatGPTConnection>> = await reader.load(Endpoints.chatGPTConnections(),
                                                                             previous: connections.map { LooseList(items: $0) })
        connections = list.map(\.items)
    }

    /// Les intégrations tierces que le serveur annonce (hors Apple Santé, qui se gère depuis l'iPhone).
    public var thirdPartyProviders: [IntegrationProvider] {
        guard let providers = status.value?.providers else { return [] }
        let found = Set(providers.keys.compactMap(IntegrationProvider.init(key:)))
        return IntegrationProvider.allCases.filter { $0 != .appleHealth && found.contains($0) }
    }

    public func state(for provider: IntegrationProvider) -> IntegrationState? {
        status.value?.state(for: provider)
    }

    public var appleHealthBridge: BridgeState? { state(for: .appleHealth)?.bridge }

    // MARK: Fournisseurs tiers

    /// Connecte un fournisseur. Rend l'adresse OAuth à ouvrir s'il en demande une.
    public func connect(_ provider: IntegrationProvider, using reader: CachingReader) async -> URL? {
        busy = provider.rawValue
        defer { busy = nil }
        do {
            let result: IntegrationConnectResult = try await reader.fetchLive(Endpoints.connectIntegration(provider))
            lastError = nil
            if result.authUrl == nil { await loadStatus(using: reader) }
            return result.authUrl
        } catch {
            lastError = error.settingsAPIError
            return nil
        }
    }

    public func disconnect(_ provider: IntegrationProvider, using reader: CachingReader) async {
        await perform(provider.rawValue, Endpoints.disconnectIntegration(provider), using: reader)
        await loadStatus(using: reader)
    }

    public func sync(_ provider: IntegrationProvider, using reader: CachingReader) async {
        await perform(provider.rawValue, Endpoints.syncIntegration(provider), using: reader)
        await loadStatus(using: reader)
    }

    // MARK: Pont Apple Santé (raccourci, app tierce)

    public func createBridgeToken(using reader: CachingReader) async {
        busy = "bridge"
        defer { busy = nil }
        do {
            let result: BridgeTokenResult = try await reader.fetchLive(Endpoints.createAppleHealthBridgeToken())
            revealedBridgeToken = result.token
            revealedWebhookURL = result.webhookUrl
            lastError = nil
            await loadStatus(using: reader)
        } catch {
            lastError = error.settingsAPIError
        }
    }

    public func revokeBridgeToken(using reader: CachingReader) async {
        forgetBridgeToken()
        await perform("bridge", Endpoints.revokeAppleHealthBridgeToken(), using: reader)
        await loadStatus(using: reader)
    }

    /// Oublie le jeton montré (fermeture de l'écran) : il n'est jamais enregistré.
    public func forgetBridgeToken() {
        revealedBridgeToken = nil
        revealedWebhookURL = nil
    }

    // MARK: ChatGPT

    /// ChatGPT garde la lecture mais ne peut plus préparer de brouillons.
    public func removeWriteAccess(_ connection: ChatGPTConnection, using reader: CachingReader) async {
        guard let request = try? Endpoints.removeChatGPTWriteAccess(connectionId: connection.id) else { return }
        if await perform(connection.id, request, using: reader) {
            await loadConnections(using: reader)
        }
    }

    /// Coupe la connexion : retirée de la liste dès que le serveur l'accepte.
    public func revoke(_ connection: ChatGPTConnection, using reader: CachingReader) async {
        guard let request = try? Endpoints.revokeChatGPTConnection(connectionId: connection.id) else { return }
        if await perform(connection.id, request, using: reader) {
            if let items = connections.value {
                connections = .loaded(items.filter { $0.id != connection.id }, isStale: false)
            }
        }
    }

    @discardableResult
    private func perform(_ marker: String, _ request: APIRequest, using reader: CachingReader) async -> Bool {
        busy = marker
        defer { busy = nil }
        do {
            _ = try await reader.sendLive(request)
            lastError = nil
            return true
        } catch {
            lastError = error.settingsAPIError
            return false
        }
    }
}
