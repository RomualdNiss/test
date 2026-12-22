import Foundation

/// L'eau ajoutée depuis un widget, notée sur disque avant tout le reste : le widget se redessine aussitôt,
/// l'envoi se fait ensuite. Rien n'est perdu si iOS suspend l'app entre les deux.
public struct WaterInbox: Sendable {
    public struct Entry: Codable, Equatable, Identifiable, Sendable {
        public var id: UUID
        public var milliliters: Int
        /// Le jour du geste (celui du widget touché), gardé même si l'envoi a lieu le lendemain.
        public var day: DayKey

        public init(id: UUID = UUID(), milliliters: Int, day: DayKey) {
            self.id = id
            self.milliliters = milliliters
            self.day = day
        }
    }

    public static let fileName = "water-inbox.json"
    public let directory: URL

    public init(directory: URL) {
        self.directory = directory
    }

    private var url: URL { directory.appendingPathComponent(Self.fileName) }

    public func entries() -> [Entry] {
        guard let data = try? Data(contentsOf: url) else { return [] }
        return (try? JSONDecoder().decode([Entry].self, from: data)) ?? []
    }

    public func add(_ entry: Entry) throws {
        try write(entries() + [entry])
    }

    /// L'ajout est dans la file d'envoi : on ne le compte plus ici.
    public func remove(_ id: UUID) throws {
        try write(entries().filter { $0.id != id })
    }

    public func clear() {
        try? FileManager.default.removeItem(at: url)
    }

    /// Les litres pas encore remis à la file, pour ce jour.
    public func liters(on day: DayKey) -> Double {
        Double(entries().filter { $0.day == day }.map(\.milliliters).reduce(0, +)) / 1000
    }

    private func write(_ entries: [Entry]) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try JSONEncoder().encode(entries).write(to: url, options: .atomic)
    }
}
