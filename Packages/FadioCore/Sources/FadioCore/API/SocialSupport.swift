import Foundation

// Aides de décodage tolérant partagées par les domaines social, gamification, bilans,
// qualité des données, intégrations, export et ChatGPT.

/// Une clé de décodage quelconque, pour lire un champ sous plusieurs noms possibles.
struct LooseKey: CodingKey {
    let stringValue: String
    let intValue: Int? = nil

    init(_ name: String) { stringValue = name }
    init?(stringValue: String) { self.stringValue = stringValue }
    init?(intValue: Int) { return nil }
}

extension KeyedDecodingContainer where K == LooseKey {
    /// La première valeur décodable parmi plusieurs noms ; `nil` si aucune (jamais d'erreur).
    func loose<T: Decodable>(_ type: T.Type, _ names: String...) -> T? {
        loose(type, names)
    }

    func loose<T: Decodable>(_ type: T.Type, _ names: [String]) -> T? {
        for name in names {
            if let value = (try? decodeIfPresent(T.self, forKey: LooseKey(name))) ?? nil {
                return value
            }
        }
        return nil
    }

    /// Un entier, même rendu en `3.0` ou en `"3"`.
    func looseInt(_ names: String...) -> Int? {
        for name in names {
            if let int = loose(Int.self, name) { return int }
            if let double = loose(Double.self, name), double.isFinite { return Int(double.rounded()) }
            if let text = loose(String.self, name), let int = Int(text) { return int }
        }
        return nil
    }

    /// Un nombre, même rendu en texte.
    func looseDouble(_ names: String...) -> Double? {
        for name in names {
            if let double = loose(Double.self, name) { return double }
            if let text = loose(String.self, name), let double = Double(text) { return double }
        }
        return nil
    }

    /// Un identifiant, nombre ou texte.
    func looseID(_ names: String...) -> FlexibleID? {
        loose(FlexibleID.self, names)
    }
}

/// Un élément de liste qui ne fait pas échouer toute la liste s'il est illisible.
struct LossyElement<Element: Decodable>: Decodable {
    let value: Element?

    init(from decoder: Decoder) throws {
        value = try? Element(from: decoder)
    }
}

/// Une liste rendue soit nue (`[…]`), soit dans une enveloppe (`{ "items": […], "nextCursor": … }`).
/// Les éléments illisibles sont ignorés plutôt que de faire échouer tout l'écran.
public struct LooseList<Element: Decodable>: Decodable {
    public var items: [Element]
    public var nextCursor: String?
    public var hasMore: Bool?

    public init(items: [Element], nextCursor: String? = nil, hasMore: Bool? = nil) {
        self.items = items
        self.nextCursor = nextCursor
        self.hasMore = hasMore
    }

    /// Noms d'enveloppe connus, du plus courant au plus rare.
    static var envelopeKeys: [String] {
        ["items", "data", "results", "users", "posts", "comments", "friends", "requests", "notifications",
         "badges", "unlocks", "objectives", "leaderboard", "entries", "insights", "issues", "connections",
         "drafts", "feed", "list"]
    }

    public init(from decoder: Decoder) throws {
        if let array = try? decoder.singleValueContainer().decode([LossyElement<Element>].self) {
            items = array.compactMap(\.value)
            return
        }
        let c = try decoder.container(keyedBy: LooseKey.self)
        var found: [Element]?
        for key in Self.envelopeKeys {
            if let array = c.loose([LossyElement<Element>].self, key) {
                found = array.compactMap(\.value)
                break
            }
        }
        if found == nil {
            // Clé inconnue : la première liste lisible, par ordre alphabétique des clés (déterministe).
            for key in c.allKeys.sorted(by: { $0.stringValue < $1.stringValue }) where !Self.envelopeKeys.contains(key.stringValue) {
                if let array = try? c.decode([LossyElement<Element>].self, forKey: key) {
                    found = array.compactMap(\.value)
                    break
                }
            }
        }
        // `{}` ou `{ok:true}` : une liste vide, pas une erreur.
        items = found ?? []
        nextCursor = c.loose(String.self, "nextCursor", "cursor")
        hasMore = c.loose(Bool.self, "hasMore")
    }
}

extension LooseList: Equatable where Element: Equatable {}
extension LooseList: Sendable where Element: Sendable {}

enum PathSegment {
    /// Un identifiant inséré dans un chemin, encodé pour ne jamais casser l'URL.
    static func encode(_ raw: String) -> String {
        var allowed = CharacterSet.urlPathAllowed
        allowed.remove(charactersIn: "/?#")
        return raw.addingPercentEncoding(withAllowedCharacters: allowed) ?? raw
    }
}
