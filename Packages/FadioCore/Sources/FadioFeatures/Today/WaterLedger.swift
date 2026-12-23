import Foundation

/// L'eau notée sur cet iPhone et pas encore comprise dans la réponse du serveur, par jour.
/// Le total affiché est « ce que dit le serveur + ce registre » : il bouge dès le geste, et une réponse
/// partie avant l'envoi d'un verre ne le fait jamais revenir en arrière.
public struct WaterLedger: Equatable, Sendable {
    struct Change: Equatable, Sendable {
        let id: UUID
        let day: DayKey
        /// Négatif : de l'eau retirée.
        let liters: Double
        /// L'écriture dans la file d'envoi ; `nil` tant que le geste peut être annulé ou n'y est pas encore.
        var writeID: UUID?
    }

    private(set) var changes: [Change] = []
    private var serverTotals: [DayKey: Double] = [:]

    public init() {}

    public var pendingByDay: [DayKey: Double] {
        changes.reduce(into: [:]) { $0[$1.day, default: 0] += $1.liters }
    }

    /// Ajoute un geste, ou change sa quantité s'il attend encore (taps qui se cumulent).
    mutating func put(_ id: UUID, liters: Double, day: DayKey) {
        remove(id)
        changes.append(Change(id: id, day: day, liters: liters))
    }

    mutating func remove(_ id: UUID) {
        changes.removeAll { $0.id == id }
    }

    mutating func queued(_ id: UUID, as writeID: UUID) {
        guard let index = changes.firstIndex(where: { $0.id == id }) else { return }
        changes[index].writeID = writeID
    }

    /// Les gestes déjà partis (sortis de la file) : une lecture demandée maintenant les contiendra.
    func sent(queue: Set<UUID>) -> Set<UUID> {
        Set(changes.filter { change in change.writeID.map { !queue.contains($0) } ?? false }.map(\.id))
    }

    /// Une réponse fraîche du serveur. `sent` : ce qui était déjà parti quand la lecture a commencé.
    mutating func received(total: Double, day: DayKey, sent: Set<UUID>) {
        let known = changes.filter { $0.day == day && sent.contains($0.id) }
        changes.removeAll { $0.day == day && sent.contains($0.id) }
        if let previous = serverTotals[day] {
            // Parti pendant la lecture : si le total a bougé d'exactement ces quantités, il les contient déjà.
            var gap = total - previous - known.reduce(0) { $0 + $1.liters }
            var included: Set<UUID> = []
            var candidates: Set<UUID> = []
            for change in changes where change.day == day && change.writeID != nil {
                guard abs(gap) > 0.0005 else { break }
                gap -= change.liters
                candidates.insert(change.id)
                if abs(gap) <= 0.0005 { included = candidates }
            }
            changes.removeAll { included.contains($0.id) }
        }
        serverTotals[day] = total
    }
}
