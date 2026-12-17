import Foundation

/// Où garder la séance en cours pour qu'elle survive à un redémarrage de l'app.
public protocol LiveWorkoutStoring: Sendable {
    func load() -> LiveWorkoutState?
    /// `nil` efface la séance gardée.
    func save(_ state: LiveWorkoutState?)
}

/// Un fichier JSON par utilisateur (Application Support).
public final class FileLiveWorkoutStore: LiveWorkoutStoring, @unchecked Sendable {
    public let url: URL
    private let lock = NSLock()

    public init(url: URL) {
        self.url = url
    }

    public func load() -> LiveWorkoutState? {
        lock.withLock {
            guard let data = try? Data(contentsOf: url) else { return nil }
            return try? Self.decoder.decode(LiveWorkoutState.self, from: data)
        }
    }

    public func save(_ state: LiveWorkoutState?) {
        lock.withLock {
            guard let state else {
                try? FileManager.default.removeItem(at: url)
                return
            }
            try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            if let data = try? Self.encoder.encode(state) {
                try? data.write(to: url, options: .atomic)
            }
        }
    }

    private static let encoder: JSONEncoder = {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .secondsSince1970
        encoder.outputFormatting = [.sortedKeys]
        return encoder
    }()

    private static let decoder: JSONDecoder = {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .secondsSince1970
        return decoder
    }()
}

public final class MemoryLiveWorkoutStore: LiveWorkoutStoring, @unchecked Sendable {
    private let lock = NSLock()
    private var state: LiveWorkoutState?
    public private(set) var saveCount = 0

    public init(_ state: LiveWorkoutState? = nil) {
        self.state = state
    }

    public func load() -> LiveWorkoutState? { lock.withLock { state } }

    public func save(_ state: LiveWorkoutState?) {
        lock.withLock {
            self.state = state
            saveCount += 1
        }
    }
}

/// Retrouve l'identifiant serveur d'un objet créé hors ligne (la file le connaît une fois l'écriture partie).
public protocol LocalIDResolving: Sendable {
    func serverID(for localID: LocalID) async -> String?
}

public struct ClosureLocalIDResolver: LocalIDResolving {
    private let resolve: @Sendable (LocalID) async -> String?

    public init(_ resolve: @escaping @Sendable (LocalID) async -> String?) {
        self.resolve = resolve
    }

    public func serverID(for localID: LocalID) async -> String? { await resolve(localID) }
}

public extension LocalIDResolving {
    /// L'identifiant à utiliser pour lire le serveur : tel quel s'il n'est pas local, sinon résolu (ou nil).
    func readableID(_ id: String) async -> String? {
        guard let local = LocalID(rawValue: id) else { return id }
        return await serverID(for: local)
    }
}

/// Dates ISO 8601 de l'API (avec ou sans fractions de seconde).
public enum WorkoutDates {
    public static func parse(_ text: String?) -> Date? {
        guard let text, !text.isEmpty else { return nil }
        let withFraction = ISO8601DateFormatter()
        withFraction.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = withFraction.date(from: text) { return date }
        let plain = ISO8601DateFormatter()
        plain.formatOptions = [.withInternetDateTime]
        return plain.date(from: text)
    }

    public static func string(_ date: Date) -> String {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter.string(from: date)
    }
}

/// Nombres sans unité ni langue (libellés de la file, identifiants) : 80, 82.5, 7.25.
public enum WorkoutNumbers {
    public static func weight(_ value: Double) -> String {
        let rounded = (value * 100).rounded() / 100
        if rounded == rounded.rounded() { return String(Int(rounded)) }
        var text = String(format: "%.2f", rounded)
        while text.hasSuffix("0") { text.removeLast() }
        return text
    }
}
