import Foundation

/// Les fournisseurs connus : `apple-health`, `garmin` et `myfitnesspal` (chemins du serveur FitTrack,
/// `POST /integrations/{id}/connect` rend `{ ok, provider, url }`).
public enum IntegrationProvider: String, CaseIterable, Sendable {
    case appleHealth = "apple-health"
    case garmin
    case myFitnessPal = "myfitnesspal"

    /// La clé de ce fournisseur dans `GET /integrations` (`providers.appleHealth`…).
    public var statusKey: String {
        switch self {
        case .appleHealth: return "appleHealth"
        case .garmin: return "garmin"
        case .myFitnessPal: return "myFitnessPal"
        }
    }

    /// Retrouve le fournisseur depuis une clé de statut ou un identifiant de chemin, casse ignorée.
    public init?(key: String) {
        let folded = key.lowercased().replacingOccurrences(of: "-", with: "").replacingOccurrences(of: "_", with: "")
        guard let match = Self.allCases.first(where: {
            $0.statusKey.lowercased() == folded || $0.rawValue.replacingOccurrences(of: "-", with: "") == folded
        }) else { return nil }
        self = match
    }
}

/// L'état du pont Apple Santé (jeton pour un raccourci ou une app tierce).
public struct BridgeState: Decodable, Equatable, Sendable {
    public var active: Bool
    /// Les derniers caractères du jeton, pour le reconnaître (jamais le jeton entier).
    public var tokenHint: String?
    public var lastUsedAt: String?

    public init(active: Bool, tokenHint: String? = nil, lastUsedAt: String? = nil) {
        self.active = active
        self.tokenHint = tokenHint
        self.lastUsedAt = lastUsedAt
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: LooseKey.self)
        active = c.loose(Bool.self, "active", "enabled") ?? false
        tokenHint = c.loose(String.self, "tokenHint", "hint")
        lastUsedAt = c.loose(String.self, "lastUsedAt", "lastSeenAt")
    }
}

/// L'état d'une intégration.
public struct IntegrationState: Decodable, Equatable, Sendable {
    public var connected: Bool
    public var bridge: BridgeState?
    public var lastSyncAt: String?
    public var status: String?
    public var error: String?
    /// Faux quand le serveur n'a pas les accès du fournisseur (clés OAuth absentes, programme Garmin non
    /// approuvé) : la connexion ne peut pas aboutir. Nil si le serveur ne le dit pas.
    public var configured: Bool?

    public init(connected: Bool, configured: Bool? = nil, error: String? = nil) {
        self.connected = connected
        self.configured = configured
        self.error = error
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: LooseKey.self)
        configured = c.loose(Bool.self, "configured", "available")
        connected = c.loose(Bool.self, "connected", "isConnected", "active") ?? false
        bridge = c.loose(BridgeState.self, "bridge")
        lastSyncAt = c.loose(String.self, "lastSyncAt", "lastSyncedAt", "syncedAt")
        status = c.loose(String.self, "status")
        error = c.loose(String.self, "error", "lastError")
    }
}

/// `GET /integrations` : `{ providers: { appleHealth: { connected, bridge: { active, tokenHint } } } }`.
public struct IntegrationsStatus: Decodable, Equatable, Sendable {
    /// Par clé brute (`appleHealth`, `garmin`…) ; les fournisseurs inconnus sont gardés.
    public var providers: [String: IntegrationState]

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: LooseKey.self)
        let source = c.loose([String: LossyElement<IntegrationState>].self, "providers", "integrations")
            ?? ((try? decoder.singleValueContainer().decode([String: LossyElement<IntegrationState>].self)) ?? [:])
        providers = source.compactMapValues(\.value)
    }

    public func state(for provider: IntegrationProvider) -> IntegrationState? {
        if let exact = providers[provider.statusKey] { return exact }
        return providers.first { IntegrationProvider(key: $0.key) == provider }?.value
    }
}

/// Réponse de `connect` : l'URL OAuth à ouvrir, si le fournisseur en demande une.
public struct IntegrationConnectResult: Decodable, Equatable, Sendable {
    public var ok: Bool?
    public var authUrl: URL?
    public var connected: Bool?

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: LooseKey.self)
        ok = c.loose(Bool.self, "ok")
        let raw = c.loose(String.self, "authUrl", "authorizationUrl", "url", "redirectUrl")
        authUrl = raw.flatMap { URL(string: $0) }.flatMap { ["https", "http"].contains($0.scheme?.lowercased() ?? "") ? $0 : nil }
        connected = c.loose(Bool.self, "connected")
    }
}

/// Réponse de `POST /integrations/apple-health/bridge-token`. Le jeton n'est montré qu'une fois :
/// l'app le montre puis l'oublie, sans jamais l'enregistrer.
public struct BridgeTokenResult: Decodable, Equatable, Sendable {
    public var ok: Bool?
    public var token: String?
    public var webhookUrl: URL?
    public var bridge: BridgeState?

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: LooseKey.self)
        ok = c.loose(Bool.self, "ok")
        token = c.loose(String.self, "token")
        webhookUrl = c.loose(String.self, "webhookUrl", "url").flatMap { URL(string: $0) }
        bridge = c.loose(BridgeState.self, "bridge")
    }
}

/// Une journée de données Apple Santé à envoyer. Seuls les champs connus sont envoyés :
/// une mesure absente reste absente (inconnue, pas zéro).
public struct HealthIngestEntry: Encodable, Equatable, Sendable {
    public var date: DayKey
    public var steps: Int?
    /// Poids en kg.
    public var weight: Double?
    public var sleepHours: Double?
    public var restingHr: Double?
    public var hrv: Double?
    public var activeKcal: Double?
    /// Pesée effacée de Santé depuis le dernier envoi : la valeur envoyée alors. Le serveur ne l'efface
    /// que si le jour la porte encore (une pesée saisie depuis dans Fadio reste).
    public var weightRemoved: Double?

    public init(date: DayKey, steps: Int? = nil, weight: Double? = nil, sleepHours: Double? = nil,
                restingHr: Double? = nil, hrv: Double? = nil, activeKcal: Double? = nil, weightRemoved: Double? = nil) {
        self.date = date
        self.steps = steps
        self.weight = weight
        self.sleepHours = sleepHours
        self.restingHr = restingHr
        self.hrv = hrv
        self.activeKcal = activeKcal
        self.weightRemoved = weightRemoved
    }

    /// Vrai si l'entrée ne porte aucune mesure (inutile de l'envoyer).
    public var isEmpty: Bool {
        steps == nil && weight == nil && sleepHours == nil && restingHr == nil && hrv == nil && activeKcal == nil
            && weightRemoved == nil
    }
}

/// Corps de `POST /integrations/apple-health/ingest` : `{"entries":[{"date":"2026-12-16","steps":10432,"weight":81.2}]}`.
public struct HealthIngestPayload: Encodable, Equatable, Sendable {
    public var entries: [HealthIngestEntry]

    /// Garde les entrées non vides, une par jour (la dernière l'emporte), triées par date.
    public init(entries: [HealthIngestEntry]) {
        var byDay: [DayKey: HealthIngestEntry] = [:]
        for entry in entries where !entry.isEmpty {
            byDay[entry.date] = entry
        }
        self.entries = byDay.values.sorted { $0.date < $1.date }
    }

    /// Découpe en lots (l'ingest est limité à 20 appels par minute : mieux vaut peu de gros lots).
    public func batches(maxEntries: Int) -> [HealthIngestPayload] {
        guard maxEntries > 0, entries.count > maxEntries else { return entries.isEmpty ? [] : [self] }
        return stride(from: 0, to: entries.count, by: maxEntries).map {
            HealthIngestPayload(entries: Array(entries[$0..<min($0 + maxEntries, entries.count)]))
        }
    }
}

/// Réponse de l'ingest (non documentée) : `{ ok, accepted, duplicate }` au mieux.
public struct HealthIngestResult: Decodable, Equatable, Sendable {
    public var ok: Bool?
    public var accepted: Int?
    public var duplicate: Bool

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: LooseKey.self)
        ok = c.loose(Bool.self, "ok")
        accepted = c.looseInt("accepted", "count", "imported", "saved", "processed")
        duplicate = c.loose(Bool.self, "duplicate") ?? false
    }
}
