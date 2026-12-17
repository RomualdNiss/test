import Foundation

/// Les horodatages du social (`createdAt`, `readAt`…) : ISO 8601, avec ou sans fractions de seconde,
/// ou un simple jour `YYYY-MM-DD`.
public enum SocialTime {
    public static func date(_ text: String?) -> Date? {
        guard let text, !text.isEmpty else { return nil }
        let withFraction = ISO8601DateFormatter()
        withFraction.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = withFraction.date(from: text) { return date }
        let plain = ISO8601DateFormatter()
        plain.formatOptions = [.withInternetDateTime]
        if let date = plain.date(from: text) { return date }
        if let day = DayKey(String(text.prefix(10))), text.count == 10 {
            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = TimeZone(identifier: "UTC") ?? .current
            return calendar.date(from: DateComponents(year: day.year, month: day.month, day: day.day))
        }
        return nil
    }

    /// Le jour de l'utilisateur (fuseau du profil) où l'horodatage tombe.
    public static func day(_ text: String?, in context: FadioContext) -> DayKey? {
        if let date = date(text) { return context.day(for: date) }
        return text.flatMap { DayKey(String($0.prefix(10))) }
    }
}

/// Une personne telle que les écrans du social la montrent (ami, auteur, résultat de recherche).
public struct PersonRow: Equatable, Hashable, Identifiable, Sendable {
    public var id: String
    public var name: String?
    public var username: String?
    public var avatarURL: URL?

    public init(id: String, name: String? = nil, username: String? = nil, avatarURL: URL? = nil) {
        self.id = id
        self.name = name
        self.username = username
        self.avatarURL = avatarURL
    }

    public init(_ user: SocialUser) {
        self.init(id: user.id, name: user.shownName, username: user.username,
                  avatarURL: user.avatarUrl.flatMap(SafeURL.http))
    }

    /// Le texte affiché : le nom, sinon le pseudo, sinon rien (l'écran met « Quelqu'un »).
    public var title: String? { name ?? username.map { "@\($0)" } }

    /// Initiales pour l'avatar par défaut (deux lettres au plus).
    public var initials: String {
        let source = (name ?? username ?? "").trimmingCharacters(in: .whitespaces)
        let parts = source.split(separator: " ").prefix(2)
        let letters = parts.compactMap { $0.first.map(String.init) }.joined()
        return letters.isEmpty ? "?" : letters.uppercased()
    }
}

/// Une URL distante n'est acceptée qu'en http(s) (jamais `file:`, `javascript:`…).
public enum SafeURL {
    public static func http(_ text: String) -> URL? {
        guard let url = URL(string: text), let scheme = url.scheme?.lowercased(),
              scheme == "https" || scheme == "http" else { return nil }
        return url
    }
}

extension Loadable {
    /// Modifie la valeur montrée (chargée, ou gardée pendant un chargement ou après un échec).
    mutating func socialModify(_ change: (inout Value) -> Void) {
        switch self {
        case .loaded(var value, let stale):
            change(&value)
            self = .loaded(value, isStale: stale)
        case .failed(let error, .some(var value)):
            change(&value)
            self = .failed(error, previous: value)
        case .loading(.some(var value)):
            change(&value)
            self = .loading(previous: value)
        default:
            break
        }
    }
}

extension Error {
    /// L'erreur d'API, ou une erreur réseau générique.
    var socialAPIError: APIError { self as? APIError ?? APIError(kind: .transport, detail: String(describing: self)) }
}
