import Foundation

/// Le lien d'invitation : celui de FitTrack web (`…/#/social/<pseudo>`), qui ouvre la recherche sur ce pseudo.
public enum SocialInvite {
    public static let webBase = "https://fit-track-eight-iota.vercel.app/"

    /// Le pseudo tel qu'il voyage dans le lien (minuscules, sans `@` ni espaces) ; `nil` s'il est vide.
    public static func handle(_ username: String?) -> String? {
        let trimmed = (username ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: "@"))
            .lowercased()
        return trimmed.isEmpty ? nil : trimmed
    }

    public static func link(username: String?) -> URL? {
        guard let value = handle(username),
              let encoded = value.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed.subtracting(CharacterSet(charactersIn: "/?#"))) else {
            return nil
        }
        return URL(string: webBase + "#/social/" + encoded)
    }

    /// Le pseudo d'un lien d'invitation (web ou `fadiotest://social/<pseudo>`), pour ouvrir la recherche.
    public static func username(from url: URL) -> String? {
        let text: String
        if let fragment = url.fragment, fragment.hasPrefix("/social/") {
            text = String(fragment.dropFirst("/social/".count))
        } else if url.scheme?.lowercased() == "fadiotest", url.host?.lowercased() == "social" {
            text = url.path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        } else {
            return nil
        }
        return handle(text.removingPercentEncoding ?? text)
    }
}
