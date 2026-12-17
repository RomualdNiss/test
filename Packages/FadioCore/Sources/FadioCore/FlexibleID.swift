import Foundation

/// Un identifiant que l'API rend tantôt en nombre (`812`), tantôt en texte (`"uuid"`).
/// On le garde sous forme de texte, en se souvenant de sa forme pour le renvoyer à l'identique.
public struct FlexibleID: Hashable, Codable, Sendable, CustomStringConvertible, ExpressibleByStringLiteral, ExpressibleByIntegerLiteral {
    public let rawValue: String
    public let isNumeric: Bool

    public init(_ value: String) {
        rawValue = value
        isNumeric = false
    }

    public init(_ value: Int) {
        rawValue = String(value)
        isNumeric = true
    }

    public init(stringLiteral value: String) { self.init(value) }
    public init(integerLiteral value: Int) { self.init(value) }

    public var description: String { rawValue }

    public init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if let int = try? c.decode(Int.self) {
            self.init(int)
        } else if let double = try? c.decode(Double.self), double.rounded() == double, abs(double) < 9e15 {
            self.init(Int(double))
        } else {
            self.init(try c.decode(String.self))
        }
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        if isNumeric, let int = Int(rawValue) {
            try c.encode(int)
        } else {
            try c.encode(rawValue)
        }
    }

    // L'égalité ne dépend que du texte : 812 et "812" désignent la même chose.
    public static func == (lhs: FlexibleID, rhs: FlexibleID) -> Bool { lhs.rawValue == rhs.rawValue }
    public func hash(into hasher: inout Hasher) { hasher.combine(rawValue) }
}
