import Foundation

/// Filtres de `GET /workouts/sessions`.
public struct WorkoutSessionQuery: Equatable, Sendable {
    public enum View: String, Sendable { case summary, full }

    /// `summary` (léger, paginé) est conseillé par la doc pour les listes.
    public var view: View?
    public var status: WorkoutStatus?
    public var date: DayKey?
    public var from: DayKey?
    public var to: DayKey?
    /// 100 au plus côté serveur ; la valeur est bornée ici.
    public var limit: Int?
    /// Le `nextCursor` de la page précédente.
    public var cursor: String?

    public static let maximumLimit = 100

    public init(view: View? = .summary, status: WorkoutStatus? = nil, date: DayKey? = nil, from: DayKey? = nil,
                to: DayKey? = nil, limit: Int? = nil, cursor: String? = nil) {
        self.view = view
        self.status = status
        self.date = date
        self.from = from
        self.to = to
        self.limit = limit
        self.cursor = cursor
    }

    /// La même requête, page suivante.
    public func next(cursor: String) -> WorkoutSessionQuery {
        var copy = self
        copy.cursor = cursor
        return copy
    }

    var items: [String: String] {
        var query: [String: String] = [:]
        query.workoutSet("view", view?.rawValue)
        query.workoutSet("status", status?.rawValue)
        query.workoutSet("date", date?.rawValue)
        query.workoutSet("from", from?.rawValue)
        query.workoutSet("to", to?.rawValue)
        query.workoutSet("limit", limit.map { String(min(max($0, 1), Self.maximumLimit)) })
        query.workoutSet("cursor", cursor)
        return query
    }
}

public extension Endpoints {
    // MARK: Séances

    static func workoutSessions(_ query: WorkoutSessionQuery = WorkoutSessionQuery()) -> APIRequest {
        .get("/workouts/sessions", query: query.items)
    }

    /// Réponse : `{ session }` (voir `WorkoutResponsePointers.session`).
    static func createWorkoutSession(_ input: WorkoutSessionInput) throws -> APIRequest {
        try .write(.post, "/workouts/sessions", json: input)
    }

    /// Une séance complète (exercices et séries).
    static func workoutSession(_ sessionId: String) -> APIRequest {
        .get(sessionPath(sessionId))
    }

    static func updateWorkoutSession(_ sessionId: String, _ patch: WorkoutSessionPatch) throws -> APIRequest {
        try .write(.patch, sessionPath(sessionId), json: patch)
    }

    static func deleteWorkoutSession(_ sessionId: String) -> APIRequest {
        .write(.delete, sessionPath(sessionId))
    }

    // MARK: Direct

    /// Chronomètre et appareil actif d'une séance en cours. Réponse : `{ live }`.
    static func liveWorkoutSession(_ sessionId: String) -> APIRequest {
        .get(sessionPath(sessionId, "live"))
    }

    static func startWorkoutSession(_ sessionId: String, _ input: WorkoutDeviceInput = WorkoutDeviceInput()) throws -> APIRequest {
        try .write(.post, sessionPath(sessionId, "start"), json: input)
    }

    static func pauseWorkoutSession(_ sessionId: String, _ input: WorkoutDeviceInput = WorkoutDeviceInput()) throws -> APIRequest {
        try .write(.post, sessionPath(sessionId, "pause"), json: input)
    }

    static func resumeWorkoutSession(_ sessionId: String, _ input: WorkoutDeviceInput = WorkoutDeviceInput()) throws -> APIRequest {
        try .write(.post, sessionPath(sessionId, "resume"), json: input)
    }

    /// Termine la séance. Le serveur ajoute la dépense à la journée et recalcule records et badges.
    static func finishWorkoutSession(_ sessionId: String, _ input: WorkoutFinishInput) throws -> APIRequest {
        try .write(.post, sessionPath(sessionId, "finish"), json: input)
    }

    /// Corrige la dépense d'une séance : corps `{activeCalories, intensity, source, sessionSteps, details}`.
    static func updateWorkoutEnergy(_ sessionId: String, _ energy: WorkoutEnergy) throws -> APIRequest {
        try .write(.patch, sessionPath(sessionId, "energy"), json: energy)
    }

    // MARK: Exercices de la séance

    /// Réponse supposée : `{ exercise }` (voir `WorkoutResponsePointers.sessionExercise`).
    static func addSessionExercise(sessionId: String, _ input: SessionExerciseInput) throws -> APIRequest {
        try .write(.post, sessionPath(sessionId, "exercises"), json: input)
    }

    /// `exerciseIds` : les identifiants des exercices DE LA SÉANCE, dans le nouvel ordre.
    static func reorderSessionExercises(sessionId: String, exerciseIds: [String]) throws -> APIRequest {
        try .write(.post, sessionPath(sessionId, "exercises", "reorder"), json: ["exerciseIds": exerciseIds])
    }

    static func updateSessionExercise(sessionId: String, _ sessionExerciseId: String, _ patch: SessionExercisePatch) throws -> APIRequest {
        try .write(.patch, sessionPath(sessionId, "exercises", sessionExerciseId), json: patch)
    }

    static func deleteSessionExercise(sessionId: String, _ sessionExerciseId: String) -> APIRequest {
        .write(.delete, sessionPath(sessionId, "exercises", sessionExerciseId))
    }

    // MARK: Séries

    /// Réponse supposée : `{ set }` (voir `WorkoutResponsePointers.set`).
    static func addWorkoutSet(sessionExerciseId: String, _ input: SetInput) throws -> APIRequest {
        try .write(.post, workoutPath("workouts", "exercises", sessionExerciseId, "sets"), json: input)
    }

    static func updateWorkoutSet(sessionExerciseId: String, _ setId: String, _ input: SetInput) throws -> APIRequest {
        try .write(.patch, workoutPath("workouts", "exercises", sessionExerciseId, "sets", setId), json: input)
    }

    /// Corrige une série et efface (`null`) les champs nommés dans `clearing`.
    static func updateWorkoutSet(sessionExerciseId: String, _ setId: String, _ input: SetInput, clearing: [String]) throws -> APIRequest {
        try .write(.patch, workoutPath("workouts", "exercises", sessionExerciseId, "sets", setId), json: SetCorrection(input: input, clearing: clearing))
    }

    static func deleteWorkoutSet(sessionExerciseId: String, _ setId: String) -> APIRequest {
        .write(.delete, workoutPath("workouts", "exercises", sessionExerciseId, "sets", setId))
    }

    // MARK: Envoi d'un bloc, import

    /// Une séance faite hors ligne, exercices et séries compris. Réponse supposée : `{ session }`.
    static func commitWorkoutSession(_ input: WorkoutCommitInput) throws -> APIRequest {
        try .write(.post, "/workouts/sessions/commit", json: input)
    }

    /// Importe un historique ; `json` est le fichier tel quel (`{"sessions":[…]}`), non relu ici.
    static func importWorkouts(json: Data, idempotencyKey: String? = UUID().uuidString) -> APIRequest {
        APIRequest(method: .post, path: "/workouts/import", body: json, idempotencyKey: idempotencyKey)
    }

    private static func sessionPath(_ sessionId: String, _ rest: String...) -> String {
        "/" + (["workouts", "sessions", sessionId] + rest).joined(separator: "/")
    }
}

/// Une série corrigée, avec les champs vidés envoyés en `null` (un champ absent garderait l'ancienne valeur).
private struct SetCorrection: Encodable {
    let input: SetInput
    let clearing: [String]

    private struct Key: CodingKey {
        let stringValue: String
        var intValue: Int? { nil }
        init(_ name: String) { stringValue = name }
        init?(stringValue: String) { self.stringValue = stringValue }
        init?(intValue: Int) { nil }
    }

    func encode(to encoder: Encoder) throws {
        try input.encode(to: encoder)
        var c = encoder.container(keyedBy: Key.self)
        for name in clearing { try c.encodeNil(forKey: Key(name)) }
    }
}
