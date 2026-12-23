import Foundation

/// Ce qui écrit : la file hors ligne de l'utilisateur (l'app la vide dès que possible).
public protocol WriteQueueing: Sendable {
    @discardableResult
    func enqueue(_ request: APIRequest, label: String?, produces: PendingWrite.Produces?) async throws -> PendingWrite
    /// Les écritures pas encore acceptées par le serveur.
    func pendingIDs() async -> Set<UUID>
}

public extension WriteQueueing {
    func pendingIDs() async -> Set<UUID> { [] }

    @discardableResult
    func enqueue(_ request: APIRequest, label: String? = nil) async throws -> PendingWrite {
        try await enqueue(request, label: label, produces: nil)
    }
}

/// Tout ce dont un modèle de vue a besoin pour lire, écrire et savoir quel jour on est.
public struct FadioContext: Sendable {
    public let reader: CachingReader
    public let writer: any WriteQueueing
    public let now: @Sendable () -> Date
    /// Le fuseau du profil : c'est lui qui définit « aujourd'hui ».
    public let timeZone: @Sendable () -> TimeZone

    public init(reader: CachingReader, writer: any WriteQueueing,
                now: @escaping @Sendable () -> Date = { Date() },
                timeZone: @escaping @Sendable () -> TimeZone = { .current }) {
        self.reader = reader
        self.writer = writer
        self.now = now
        self.timeZone = timeZone
    }

    /// Aujourd'hui, pour l'utilisateur.
    public var today: DayKey { DayKey(date: now(), timeZone: timeZone()) }

    public func day(for date: Date) -> DayKey { DayKey(date: date, timeZone: timeZone()) }

    /// Calendrier grégorien dans le fuseau du profil, semaine commençant le lundi.
    public var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone()
        calendar.firstWeekday = 2
        calendar.minimumDaysInFirstWeek = 4
        return calendar
    }

    /// L'heure locale (0–23) de l'utilisateur, pour les suggestions qui suivent la journée.
    public var hour: Int { calendar.component(.hour, from: now()) }

    /// Le début (minuit) d'un jour, dans le fuseau du profil.
    public func startOfDay(_ day: DayKey) -> Date {
        calendar.date(from: DateComponents(year: day.year, month: day.month, day: day.day)) ?? now()
    }

    /// Le lundi de la semaine qui contient `day`.
    public func weekStart(containing day: DayKey) -> DayKey {
        let date = startOfDay(day)
        let weekday = calendar.component(.weekday, from: date) // 1 = dimanche
        let offset = (weekday + 5) % 7 // lundi → 0
        return day.adding(days: -offset)
    }
}

/// Une file qui n'envoie rien : pour les aperçus et les tests.
public final class RecordingWriter: WriteQueueing, @unchecked Sendable {
    private let lock = NSLock()
    private var recorded: [PendingWrite] = []
    public var failure: Error?
    /// Vrai : les écritures restent « en attente », comme sans réseau.
    public var keepsPending = false

    public init() {}

    public func pendingIDs() async -> Set<UUID> { keepsPending ? Set(writes.map(\.id)) : [] }

    public func enqueue(_ request: APIRequest, label: String?, produces: PendingWrite.Produces?) async throws -> PendingWrite {
        if let failure { throw failure }
        let id = UUID()
        var request = request
        request.idempotencyKey = id.uuidString
        let write = PendingWrite(id: id, request: request, createdAt: Date(), attempts: 0, produces: produces, label: label)
        lock.withLock { recorded.append(write) }
        return write
    }

    public var writes: [PendingWrite] { lock.withLock { recorded } }
}
