import AuthenticationServices
import Foundation
import Supabase

/// Pourquoi la connexion a échoué, en clair. Une raison inconnue garde le message et le code du serveur :
/// mieux vaut une phrase technique qu'une fausse piste (« vérifie tes identifiants » quand le réglage est chez nous).
enum SignInProblem {
    /// Le texte à montrer ; nil si la personne a simplement annulé.
    static func message(for error: Error) -> String? {
        if error is CancellationError { return nil }
        if let error = error as? URLError {
            switch error.code {
            case .cancelled: return nil
            case .notConnectedToInternet, .networkConnectionLost, .dataNotAllowed, .internationalRoamingOff:
                return String(localized: "signin.error.offline")
            default:
                return String(localized: "signin.error.unreachable \(error.code.rawValue)")
            }
        }
        if let error = error as? ASWebAuthenticationSessionError {
            return error.code == .canceledLogin ? nil : other(error.localizedDescription, code: "web \(error.errorCode)")
        }
        if let error = error as? ASAuthorizationError {
            return error.code == .canceled ? nil : String(localized: "signin.error.apple \(error.errorCode)")
        }
        guard let error = error as? AuthError else { return other(error.localizedDescription, code: nil) }
        // Refusé sur la page de Google : un choix, pas une panne.
        if case .pkceGrantCodeExchange(_, let reason, let code) = error {
            let code = code ?? ""
            if reason == "access_denied", code.isEmpty { return nil }
            return known(code) ?? other(error.message, code: code.isEmpty ? reason : code)
        }
        let code = error.errorCode.rawValue
        return known(code) ?? other(error.message, code: code)
    }

    /// Les raisons que la personne peut comprendre et corriger.
    static func known(_ code: String) -> String? {
        switch code {
        case "invalid_credentials": return String(localized: "signin.error.credentials")
        case "email_not_confirmed": return String(localized: "signin.error.notConfirmed")
        case "email_exists", "user_already_exists": return String(localized: "signin.error.exists")
        case "weak_password": return String(localized: "signin.error.weakPassword")
        case "same_password": return String(localized: "signin.error.samePassword")
        case "otp_expired": return String(localized: "signin.error.code")
        case "email_address_invalid": return String(localized: "signin.error.email")
        case "over_email_send_rate_limit": return String(localized: "signin.error.tooManyEmails")
        case "over_request_rate_limit": return String(localized: "signin.error.tooManyTries")
        case "user_banned": return String(localized: "signin.error.banned")
        case "signup_disabled": return String(localized: "signin.error.signupClosed")
        case "provider_disabled", "oauth_provider_not_supported", "email_provider_disabled":
            return String(localized: "signin.error.providerOff")
        default: return nil
        }
    }

    private static func other(_ detail: String, code: String?) -> String {
        guard let code, !code.isEmpty, code != "unknown" else { return String(localized: "signin.error.other \(detail)") }
        return String(localized: "signin.error.other \("\(detail) (\(code))")")
    }
}
