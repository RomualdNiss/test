import Foundation
import FadioCore

extension APIError {
    /// Un message pour l'utilisateur, jamais technique.
    var userMessage: String {
        switch kind {
        case .transport: return String(localized: "error.offline")
        case .notSignedIn, .unauthorized: return String(localized: "error.signedOut")
        case .validation: return String(localized: "error.validation")
        case .forbidden, .notFound: return String(localized: "error.notAllowed")
        case .conflict: return String(localized: "error.conflict")
        case .rateLimited: return String(localized: "error.rateLimited")
        case .server: return String(localized: "error.server")
        case .unexpectedStatus, .decoding: return String(localized: "error.generic")
        }
    }
}

extension Error {
    var userMessage: String {
        (self as? APIError)?.userMessage ?? String(localized: "error.generic")
    }
}
