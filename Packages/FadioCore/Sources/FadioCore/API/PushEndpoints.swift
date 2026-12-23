import Foundation

/// Un iPhone qui accepte les notifications du serveur (APNs).
public struct PushDevice: Encodable, Equatable, Sendable {
    public struct Kinds: Encodable, Equatable, Sendable {
        /// Réactions, commentaires, demandes d'amis, défis.
        public var friends: Bool
        /// Le bilan de la semaine.
        public var reports: Bool

        public init(friends: Bool, reports: Bool) {
            self.friends = friends
            self.reports = reports
        }
    }

    public var token: String
    /// `production` (TestFlight, App Store) ou `sandbox` (lancée depuis Xcode).
    public var environment: String
    public var bundleId: String
    public var locale: String
    public var kinds: Kinds

    public init(token: String, isSandbox: Bool, bundleId: String, locale: String, kinds: Kinds) {
        self.token = token
        environment = isSandbox ? "sandbox" : "production"
        self.bundleId = bundleId
        self.locale = locale
        self.kinds = kinds
    }
}

public struct PushRegistration: Decodable, Equatable, Sendable {
    /// Faux tant que le serveur n'a pas sa clé Apple : rien ne partira.
    public var configured: Bool

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: LooseKey.self)
        configured = c.loose(Bool.self, "configured") ?? false
    }
}

public extension Endpoints {
    /// Inscrit cet iPhone (ou met à jour ce qu'il veut recevoir).
    static func registerPush(_ device: PushDevice) throws -> APIRequest {
        try .write(.post, "/push/apns/register", json: device)
    }

    static func unregisterPush(token: String) throws -> APIRequest {
        struct Body: Encodable { let token: String }
        return try .write(.post, "/push/apns/unregister", json: Body(token: token))
    }
}
