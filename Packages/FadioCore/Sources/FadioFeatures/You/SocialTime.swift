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

/// Quand une chose s'est passée, au calendrier du profil. On compte en jours du calendrier et non en
/// écart arrondi : vendredi soir vu lundi matin fait ~2,5 jours, que le format relatif du système
/// dit « avant-hier » alors que c'était il y a trois jours.
public enum DayMoment: Equatable, Sendable {
    /// Aujourd'hui : l'écart court suffit (« il y a 2 h »).
    case today
    case yesterday
    /// Avant-hier, plus tôt, ou un jour à venir (horloge décalée) : on nomme le jour.
    case day(DayKey)

    public static func of(_ day: DayKey, in context: FadioContext) -> DayMoment {
        let today = context.today
        if day == today { return .today }
        if day == today.adding(days: -1) { return .yesterday }
        return .day(day)
    }

    public static func of(_ date: Date, in context: FadioContext) -> DayMoment {
        of(context.day(for: date), in: context)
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
        // Le serveur rend volontiers `""` pour un nom absent : traité comme absent.
        self.name = Self.nonBlank(name)
        self.username = Self.nonBlank(username)
        self.avatarURL = avatarURL
    }

    public init(_ user: SocialUser) {
        self.init(id: user.id, name: Self.nonBlank(user.displayName) ?? Self.nonBlank(user.username), username: user.username,
                  avatarURL: AvatarLink.url(user.avatarUrl))
    }

    private static func nonBlank(_ text: String?) -> String? {
        guard let text, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        return text
    }

    /// Le texte affiché : le nom, sinon le pseudo, sinon rien (l'écran met « Quelqu'un »).
    public var title: String? { name ?? username.map { "@\($0)" } }

    /// Initiales pour l'avatar par défaut (deux lettres au plus) ; vide si aucun nom : la vue montre
    /// alors une silhouette, jamais « ? ».
    public var initials: String {
        let source = (name ?? username ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let parts = source.split(whereSeparator: { $0.isWhitespace }).prefix(2)
        let letters = parts.compactMap { part in part.first(where: { $0.isLetter || $0.isNumber }).map(String.init) }.joined()
        return letters.uppercased()
    }
}

/// Une URL distante n'est acceptée qu'en http(s) (jamais `file:`, `javascript:`…).
public enum SafeURL {
    public static func http(_ text: String) -> URL? {
        guard let url = URL(string: text), let scheme = url.scheme?.lowercased(),
              scheme == "https" || scheme == "http" else { return nil }
        return url
    }

    /// Une photo de profil : http(s), ou image intégrée `data:image/…;base64` (voir `AvatarLink`).
    public static func avatar(_ text: String) -> URL? {
        AvatarLink.url(text)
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
