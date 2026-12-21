import Foundation

// Confidentialité et invitation (lot Social).

/// Qui voit une donnée.
public enum SocialAudience: Equatable, Sendable {
    /// Tout le monde (profil public).
    case everyone
    case friends
    case onlyMe
    /// Seulement ce que tu partages, avec la visibilité choisie au partage.
    case whenShared
    /// Jamais partagé par FADIO.
    case never
    /// Pas encore possible (l'API ne le gère pas).
    case notAvailable
}

/// Les types de données dont l'écran « Ce que voient tes amis » parle.
public enum SocialDataKind: String, CaseIterable, Sendable {
    case profile, workouts, records, leaderboard, runs, weight, nutrition
}

public struct SocialPrivacyLine: Equatable, Identifiable, Sendable {
    public var kind: SocialDataKind
    public var audience: SocialAudience
    public var id: SocialDataKind { kind }
}

/// Ce que l'API fait réellement de chaque donnée. Seule la visibilité du profil se règle (Réglages › Profil) ;
/// une visibilité par type de donnée demande une évolution du backend.
public enum SocialPrivacy {
    public static func lines(profileVisibility: SocialVisibility?) -> [SocialPrivacyLine] {
        let profile: SocialAudience
        switch profileVisibility {
        case .public?: profile = .everyone
        case .private?: profile = .onlyMe
        case .friends?, nil: profile = .friends
        }
        return [
            SocialPrivacyLine(kind: .profile, audience: profile),
            SocialPrivacyLine(kind: .workouts, audience: .whenShared),
            SocialPrivacyLine(kind: .records, audience: .whenShared),
            // Le classement ne montre que les amis (XP, niveau, série de journal).
            SocialPrivacyLine(kind: .leaderboard, audience: .friends),
            SocialPrivacyLine(kind: .runs, audience: .notAvailable),
            SocialPrivacyLine(kind: .weight, audience: .never),
            SocialPrivacyLine(kind: .nutrition, audience: .never),
        ]
    }
}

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
