import Foundation

// Le jeûne suit le compte : chaque changement est noté dans une boîte d'envoi (sur l'iPhone), puis envoyé.
// Rien n'est envoyé à un serveur qui ne connaît pas les jeûnes : tout reste alors sur l'iPhone, comme avant.

extension FastingSession {
    init?(_ record: FastingRecord) {
        guard let id = UUID(uuidString: record.id), let plan = FastingPlan(rawValue: record.plan),
              let start = WorkoutDates.parse(record.startedAt) else { return nil }
        self.init(start: start, plan: plan, end: WorkoutDates.parse(record.endedAt), id: id)
    }

    /// Le même jeûne, à la seconde près (les dates reviennent arrondies du serveur).
    func matches(_ other: FastingSession) -> Bool {
        func close(_ a: Date?, _ b: Date?) -> Bool {
            switch (a, b) {
            case (nil, nil): return true
            case let (a?, b?): return abs(a.timeIntervalSince(b)) < 1
            default: return false
            }
        }
        return id == other.id && plan == other.plan && close(start, other.start) && close(end, other.end)
    }
}

/// L'état du jeûne sur cet iPhone, et ce qu'il devient avec celui du serveur.
struct FastingState: Equatable, Sendable {
    var current: FastingSession?
    /// Terminés, le plus récent d'abord.
    var history: [FastingSession]
    var plan: FastingPlan

    /// Le serveur fait foi ; un jeûne qu'il ne connaît pas (refusé, trop ancien pour sa liste) est gardé.
    func merged(with server: [FastingSession], limit: Int) -> FastingState {
        let local = ([current].compactMap { $0 } + history)
        // Identique à la seconde près : on garde la version de l'iPhone, pour ne pas relancer l'écran verrouillé.
        let known = server.map { remote in local.first { $0.matches(remote) } ?? remote }
        let knownIDs = Set(known.compactMap(\.id))

        var result = self
        if let running = known.filter({ $0.end == nil }).max(by: { $0.start < $1.start }) {
            result.current = running
        } else if let mine = current {
            // Remplacé ou terminé ailleurs : il disparaît d'ici aussi.
            let isKnown = mine.id.map { knownIDs.contains($0) } ?? false
            let isReplaced = known.contains { $0.start > mine.start }
            if isKnown || isReplaced { result.current = nil }
        }
        let kept = history.filter { session in
            guard let id = session.id else { return true }
            return !knownIDs.contains(id)
        }
        result.history = Array((known.filter { $0.end != nil } + kept).sorted { $0.start > $1.start }.prefix(limit))

        if let running = result.current {
            result.plan = running.plan
        } else if let latest = known.max(by: { $0.start < $1.start }), !local.contains(where: { $0.id == latest.id }) {
            // Un jeûne fait sur un autre appareil : son plan est le dernier choisi.
            result.plan = latest.plan
        }
        return result
    }
}

extension NutritionMemory {
    /// Envoie ce qui attend, puis reprend l'état du compte. À appeler au lancement, après chaque changement
    /// et après chaque envoi abouti. Demandée pendant une synchronisation, elle recommence juste après.
    public func syncFasting(_ context: FadioContext, label: String? = nil) async {
        needsFastingSync = true
        guard !isSyncingFasting else { return }
        isSyncingFasting = true
        defer { isSyncingFasting = false }
        while needsFastingSync {
            needsFastingSync = false
            await syncFastingOnce(context, label: label)
        }
    }

    private func syncFastingOnce(_ context: FadioContext, label: String?) async {
        // Relevé avant la lecture : un envoi encore en route n'y serait pas visible.
        let isWaiting = !(await context.writer.pendingIDs()).isDisjoint(with: fastingWrites)
        guard let answer: Fresh<FastingResponse> = try? await context.reader.fetch(Endpoints.fasting()),
              !answer.isStale else { return }
        setFastingShared(answer.value.isConfigured)
        guard answer.value.isConfigured else { return }

        guard fastingOutbox.isEmpty else {
            await sendFastingOutbox(context, label: label)
            return
        }
        guard !isWaiting else { return }
        setFastingWrites([])
        applyFasting(answer.value.sessions.compactMap { FastingSession($0) })
    }

    private func sendFastingOutbox(_ context: FadioContext, label: String?) async {
        // Un changement fait pendant l'envoi s'ajoute à la boîte : il part au tour suivant de la boucle.
        while let session = fastingOutbox.first, let id = session.id {
            let input = FastingInput(plan: session.plan.rawValue, startedAt: WorkoutDates.string(session.start),
                                     endedAt: session.end.map(WorkoutDates.string))
            guard let request = try? Endpoints.saveFasting(id: id, input),
                  let write = try? await context.writer.enqueue(request, label: label) else { return }
            setFastingWrites(fastingWrites + [write.id])
            removeFromFastingOutbox(session)
        }
    }
}
