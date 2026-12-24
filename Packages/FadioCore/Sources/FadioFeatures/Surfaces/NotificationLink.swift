import Foundation

/// Ce qu'ouvre une notification touchée. Les rappels de l'iPhone rangent un lien `fadiotest://…` dans leurs données ;
/// le serveur FitTrack, lui, donne un `type` et des identifiants (son `url` est une adresse du site web).
public enum NotificationLink {
    public static let key = "url"

    /// Nil pour un lien inconnu. Une notification ne fait que naviguer : elle ne démarre jamais une séance.
    public static func link(_ text: String) -> DeepLink? {
        guard let url = URL(string: text), let link = DeepLink(url: url) else { return nil }
        return link == .startWorkout ? .training : link
    }

    /// Les données d'une notification, de l'iPhone ou du serveur.
    public static func link(userInfo: [AnyHashable: Any]) -> DeepLink? {
        if let text = userInfo[key] as? String, let link = link(text) { return link }
        guard let type = userInfo["type"] as? String else { return nil }
        switch type {
        case "friend_request_received", "friend_request_accepted":
            return .friends
        case "challenge_invite_received", "challenge_accepted":
            return .screen(.challenges)
        case "weekly_report":
            return .insight
        case _ where type.hasPrefix("social_"):
            if let id = userInfo["postId"] as? String, !id.isEmpty { return .post(id: id) }
            return .notifications
        default:
            return nil
        }
    }
}
