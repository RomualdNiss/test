import Foundation

/// Un jour calendaire de l'utilisateur, au format `YYYY-MM-DD`.
///
/// Une journée est celle de l'utilisateur, dans SON fuseau : 23 h 30 UTC le 16 décembre
/// est déjà le 17 à Paris. Ce type est le seul endroit où l'on passe d'un instant à un jour.
public struct DayKey: Hashable, Comparable, Sendable, CustomStringConvertible, Codable {
    public let year: Int
    public let month: Int
    public let day: Int

    /// Le jour qui contient `date`, vu depuis `timeZone`.
    public init(date: Date, timeZone: TimeZone) {
        let parts = Self.calendar(timeZone).dateComponents([.year, .month, .day], from: date)
        self.year = parts.year!
        self.month = parts.month!
        self.day = parts.day!
    }

    /// Lit `YYYY-MM-DD` ; rend `nil` pour un format ou une date impossible (2026-02-30).
    public init?(_ string: String) {
        let parts = string.split(separator: "-", omittingEmptySubsequences: false)
        guard parts.count == 3,
              parts[0].count == 4, parts[1].count == 2, parts[2].count == 2,
              let y = Int(parts[0]), let m = Int(parts[1]), let d = Int(parts[2]),
              (1...12).contains(m), d >= 1, d <= Self.daysInMonth(year: y, month: m)
        else { return nil }
        self.year = y
        self.month = m
        self.day = d
    }

    public var rawValue: String {
        String(format: "%04d-%02d-%02d", year, month, day)
    }

    public var description: String { rawValue }

    /// Le jour décalé de `days` jours (négatif pour reculer).
    public func adding(days: Int) -> DayKey {
        let utc = TimeZone(identifier: "UTC")!
        let calendar = Self.calendar(utc)
        let start = calendar.date(from: DateComponents(year: year, month: month, day: day))!
        return DayKey(date: calendar.date(byAdding: .day, value: days, to: start)!, timeZone: utc)
    }

    public static func < (lhs: DayKey, rhs: DayKey) -> Bool {
        (lhs.year, lhs.month, lhs.day) < (rhs.year, rhs.month, rhs.day)
    }

    // MARK: Codable : encodé comme la chaîne `YYYY-MM-DD` de l'API.

    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        let raw = try container.decode(String.self)
        guard let key = DayKey(raw) else {
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "Jour invalide : \(raw)")
        }
        self = key
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(rawValue)
    }

    // MARK: Privé

    private static func calendar(_ timeZone: TimeZone) -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        return calendar
    }

    private static func daysInMonth(year: Int, month: Int) -> Int {
        switch month {
        case 2:
            let leap = (year % 4 == 0 && year % 100 != 0) || year % 400 == 0
            return leap ? 29 : 28
        case 4, 6, 9, 11:
            return 30
        default:
            return 31
        }
    }
}
