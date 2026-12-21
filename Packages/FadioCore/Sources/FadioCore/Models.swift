import Foundation

// Les modèles sont tolérants : tout champ absent est `nil`, pour qu'un ajout côté serveur
// ne casse jamais l'app. Les nombres sont en `Double` (l'API peut rendre 9400 ou 9400.0).
// Les modèles par domaine vivent dans `API/` (Profile, Settings, Day, Nutrition…).

public enum Sex: String, Codable, CaseIterable, Sendable { case male, female, other, unknown }
public enum GoalType: String, Codable, CaseIterable, Sendable { case lose, maintain, gain }
public enum ActivityLevel: String, Codable, CaseIterable, Sendable { case sedentary, light, moderate, active, athlete }

/// `GET /onboarding/status`
public struct OnboardingStatus: Decodable, Equatable, Sendable {
    public let completed: Bool
    public var canComplete: Bool?
    public var missingRequiredFields: [String]?
    public var requiredFields: [String]?
    public var profileCompletionScore: Double?
    public var tutorialCompletedAt: String?

    public var missing: [String] { missingRequiredFields ?? [] }

    private struct Field: Decodable {
        let key: String
        init(from decoder: Decoder) throws {
            if let text = try? decoder.singleValueContainer().decode(String.self) {
                key = text
            } else {
                let object = try decoder.container(keyedBy: LenientKey.self)
                key = try object.decode(String.self, forKey: LenientKey("key"))
            }
        }
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: LenientKey.self)
        completed = try c.decode(Bool.self, forKey: LenientKey("completed"))
        canComplete = c.lenientBool(LenientKey("canComplete"))
        func fields(_ key: String) -> [String]? {
            c.lenient(LenientList<Field>.self, LenientKey(key))?.items.map(\.key)
        }
        missingRequiredFields = fields("missingRequiredFields")
        requiredFields = fields("requiredFields")
        profileCompletionScore = c.lenientDouble(LenientKey("profileCompletionScore"))
        tutorialCompletedAt = c.lenientString(LenientKey("tutorialCompletedAt"))
    }
}

// MARK: - Décodage tolérant (partagé par les modèles Profile, Settings, Day, Nutrition)

/// Une clé quelconque, pour lire un objet dont on ne connaît pas toutes les clés.
struct LenientKey: CodingKey, Hashable {
    let stringValue: String
    let intValue: Int?

    init(_ string: String) {
        stringValue = string
        intValue = nil
    }

    init?(stringValue: String) { self.init(stringValue) }

    init?(intValue: Int) {
        stringValue = String(intValue)
        self.intValue = intValue
    }
}

extension KeyedDecodingContainer {
    /// Un nombre, même envoyé en texte (`"81.4"`, `"81,4"`). `nil` si absent, nul ou illisible.
    func lenientDouble(_ key: Key) -> Double? {
        if let value = try? decodeIfPresent(Double.self, forKey: key) { return value }
        if let text = try? decodeIfPresent(String.self, forKey: key) {
            return Double(text.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ",", with: "."))
        }
        return nil
    }

    func lenientInt(_ key: Key) -> Int? {
        if let value = try? decodeIfPresent(Int.self, forKey: key) { return value }
        guard let double = lenientDouble(key), double.isFinite, abs(double) < 9e15 else { return nil }
        return Int(double.rounded())
    }

    /// Un booléen, même envoyé en `0`/`1` ou en texte.
    func lenientBool(_ key: Key) -> Bool? {
        if let value = try? decodeIfPresent(Bool.self, forKey: key) { return value }
        if let number = try? decodeIfPresent(Double.self, forKey: key) { return number != 0 }
        if let text = try? decodeIfPresent(String.self, forKey: key) {
            switch text.lowercased() {
            case "true", "1", "yes", "oui": return true
            case "false", "0", "no", "non", "": return false
            default: return nil
            }
        }
        return nil
    }

    /// Un texte, même envoyé en nombre.
    func lenientString(_ key: Key) -> String? {
        if let value = try? decodeIfPresent(String.self, forKey: key) { return value }
        if let int = try? decodeIfPresent(Int.self, forKey: key) { return String(int) }
        if let double = try? decodeIfPresent(Double.self, forKey: key) { return String(double) }
        return nil
    }

    /// N'importe quel type décodable ; `nil` plutôt qu'une erreur si la forme ne convient pas.
    func lenient<T: Decodable>(_ type: T.Type, _ key: Key) -> T? {
        (try? decodeIfPresent(T.self, forKey: key)) ?? nil
    }
}

/// Une liste rendue soit nue (`[…]`), soit dans un objet (`{"meals": […]}`, `{"items": […]}`…).
/// Les éléments illisibles sont ignorés plutôt que de faire échouer toute la liste.
public struct LenientList<Element: Decodable>: Decodable {
    public let items: [Element]

    public init(items: [Element]) {
        self.items = items
    }

    public init(from decoder: Decoder) throws {
        if let array = try? LenientArray<Element>(from: decoder) {
            items = array.values
            return
        }
        let container = try decoder.container(keyedBy: LenientKey.self)
        let preferred = ["items", "data", "results", "list"]
        let keys = preferred.map(LenientKey.init) + container.allKeys.filter { !preferred.contains($0.stringValue) }
        for key in keys where container.contains(key) {
            if let array = try? container.decode(LenientArray<Element>.self, forKey: key) {
                items = array.values
                return
            }
        }
        items = []
    }
}

/// Un tableau dont on garde les éléments lisibles.
struct LenientArray<Element: Decodable>: Decodable {
    let values: [Element]

    private struct Skip: Decodable {}

    init(from decoder: Decoder) throws {
        var container = try decoder.unkeyedContainer()
        var values: [Element] = []
        while !container.isAtEnd {
            if let value = try? container.decode(Element.self) {
                values.append(value)
            } else {
                _ = try? container.decode(Skip.self)
            }
        }
        self.values = values
    }
}

/// Un objet rendu soit enveloppé (`{"meal": {…}}`), soit à plat.
public struct LenientObject<Value: Decodable>: Decodable {
    public let value: Value

    static var envelopeKeys: [String] {
        ["meal", "item", "food", "recipe", "entry", "template", "activity", "focus", "profile",
         "settings", "data", "result"]
    }

    public init(from decoder: Decoder) throws {
        if let container = try? decoder.container(keyedBy: LenientKey.self) {
            for name in Self.envelopeKeys {
                let key = LenientKey(name)
                if container.contains(key), let nested = try? container.decode(Value.self, forKey: key) {
                    value = nested
                    return
                }
            }
        }
        value = try Value(from: decoder)
    }
}

/// Encode un segment de chemin (clé d'activité, code-barres saisi…) sans toucher aux `/` du gabarit.
enum LenientPath {
    static func component(_ raw: String) -> String {
        var allowed = CharacterSet.urlPathAllowed
        allowed.remove(charactersIn: "/?#")
        return raw.addingPercentEncoding(withAllowedCharacters: allowed) ?? raw
    }
}
