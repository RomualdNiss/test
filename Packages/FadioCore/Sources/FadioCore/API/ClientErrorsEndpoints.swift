import Foundation

/// Corps de `POST /client-errors` : `{"message":"TypeError: …","stack":"…","url":"/"}`.
/// Les textes sont tronqués : le serveur journalise, il n'a pas besoin de mégaoctets.
public struct ClientErrorReport: Encodable, Equatable, Sendable {
    public static let maxMessageLength = 1_000
    public static let maxStackLength = 8_000

    public var message: String
    public var stack: String?
    /// L'écran concerné (ex. `/today`), jamais de donnée personnelle.
    public var url: String?

    public init(message: String, stack: String? = nil, url: String? = nil) {
        self.message = String(message.prefix(Self.maxMessageLength))
        self.stack = stack.map { String($0.prefix(Self.maxStackLength)) }
        self.url = url
    }
}

extension APIRequest {
    var isPublicReport: Bool { method == .post && path == "/client-errors" }
}

public extension Endpoints {
    /// Route publique, limitée à 30 par minute : pas de clé d'idempotence, et pas de file hors ligne.
    static func reportClientError(_ report: ClientErrorReport) throws -> APIRequest {
        try .write(.post, "/client-errors", json: report, idempotencyKey: nil)
    }
}
