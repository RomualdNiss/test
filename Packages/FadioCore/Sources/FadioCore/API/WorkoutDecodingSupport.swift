import Foundation

// Aides de décodage tolérant pour les réponses d'entraînement dont la forme exacte n'est pas documentée
// (progression, records, charge, préférences). Internes au module.

/// Une clé de décodage quelconque, pour lire des réponses aux clés variables.
struct WorkoutAnyKey: CodingKey, Hashable {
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

extension KeyedDecodingContainer where Key == WorkoutAnyKey {
    /// La première clé présente (et décodable) parmi `keys`.
    func workoutFirst<T: Decodable>(_ type: T.Type, _ keys: [String]) -> T? {
        for key in keys {
            let k = WorkoutAnyKey(key)
            if contains(k), let value = try? decodeIfPresent(T.self, forKey: k) {
                return value
            }
        }
        return nil
    }

    /// Un nombre, qu'il soit envoyé en nombre ou en texte (`"82.5"`).
    func workoutNumber(_ keys: [String]) -> Double? {
        if let number = workoutFirst(Double.self, keys) { return number }
        if let text = workoutFirst(String.self, keys) { return Double(text) }
        return nil
    }

    /// Un identifiant, qu'il soit envoyé en nombre ou en texte.
    func workoutID(_ keys: [String]) -> String? {
        workoutFirst(FlexibleID.self, keys)?.rawValue
    }
}

/// Lit une liste rangée sous l'une des clés `keys`, ou directement à la racine.
/// Un élément illisible est sauté : il ne fait pas tomber toute la liste.
func workoutDecodeList<T: Decodable>(_ type: T.Type, from decoder: Decoder, keys: [String]) throws -> [T] {
    if let container = try? decoder.container(keyedBy: WorkoutAnyKey.self) {
        return container.workoutList(T.self, keys) ?? []
    }
    let items = try [WorkoutLenient<T>](from: decoder)
    return items.compactMap(\.value)
}

extension KeyedDecodingContainer where Key == WorkoutAnyKey {
    /// La liste rangée sous la première clé présente parmi `keys`, éléments illisibles sautés.
    func workoutList<T: Decodable>(_ type: T.Type, _ keys: [String]) -> [T]? {
        workoutFirst([WorkoutLenient<T>].self, keys)?.compactMap(\.value)
    }
}

/// Un élément de liste qui vaut `nil` s'il est illisible, au lieu de faire échouer la liste.
struct WorkoutLenient<T: Decodable>: Decodable {
    let value: T?

    init(from decoder: Decoder) throws {
        value = try? T(from: decoder)
    }
}

/// Pour les chemins : un identifiant tel quel (UUID, ou `LocalID.rawValue` remplacé par la file au rejeu).
func workoutPath(_ components: String...) -> String {
    "/" + components.joined(separator: "/")
}

extension Dictionary where Key == String, Value == String {
    /// Ajoute une valeur de query seulement si elle existe.
    mutating func workoutSet(_ key: String, _ value: String?) {
        if let value, !value.isEmpty { self[key] = value }
    }
}

/// Consomme un élément illisible d'un conteneur sans clés, sans échouer.
struct WorkoutSkip: Decodable {
    init(from decoder: Decoder) throws {}
}
