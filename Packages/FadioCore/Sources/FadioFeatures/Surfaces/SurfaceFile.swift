import Foundation

/// Un petit fichier partagé par l'app et ses widgets : ce que l'app dépose, l'extension le relit.
public struct SurfaceFile<Value: Codable & Equatable & Sendable>: Sendable {
    public let directory: URL
    public let name: String

    public init(directory: URL, name: String) {
        self.directory = directory
        self.name = name
    }

    private var url: URL { directory.appendingPathComponent(name) }

    public func load() -> Value? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(Value.self, from: data)
    }

    /// Écrit la valeur ; rend vrai si elle a changé (il faut alors redessiner le widget).
    @discardableResult
    public func save(_ value: Value) throws -> Bool {
        guard value != load() else { return false }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        // Dates en secondes, sans arrondi : relire le fichier rend exactement ce qui a été écrit.
        try JSONEncoder().encode(value).write(to: url, options: .atomic)
        return true
    }

    public func clear() {
        try? FileManager.default.removeItem(at: url)
    }
}

public extension DayKey {
    /// Le lundi de la semaine de ce jour (calendrier civil, sans fuseau).
    var weekStart: DayKey {
        // Le 5 janvier 1970 était un lundi.
        let days = TodayDays.between(DayKey("1970-01-05")!, self)
        return adding(days: -(((days % 7) + 7) % 7))
    }
}
