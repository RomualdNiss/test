import Foundation
import Observation

/// Partager une séance terminée dans le fil : un mot, une visibilité, puis la file s'en charge.
@MainActor
@Observable
public final class ShareWorkoutModel {
    public private(set) var session: Loadable<WorkoutSession?> = .idle
    public var note = ""
    public var visibility: SocialVisibility = .friends
    public private(set) var isShared = false
    public var writeError: APIError?

    /// Longueur maximale du mot (l'écran compte les caractères).
    public static let noteLimit = 500

    public let sessionID: String
    private let context: FadioContext

    public init(sessionID: String, context: FadioContext) {
        self.sessionID = sessionID
        self.context = context
    }

    public func load() async {
        session.startLoading()
        let result: Loadable<WorkoutSessionEnvelope> = await context.reader.load(Endpoints.workoutSession(sessionID), previous: .idle)
        switch result {
        case .loaded(let envelope, let stale): session = .loaded(envelope.session, isStale: stale)
        case .failed(let error, _): session = .failed(error, previous: session.value)
        default: break
        }
    }

    public var trimmedNote: String? {
        let text = String(note.trimmingCharacters(in: .whitespacesAndNewlines).prefix(Self.noteLimit))
        return text.isEmpty ? nil : text
    }

    public func share(label: String? = nil) async {
        guard !isShared else { return }
        do {
            let request = try Endpoints.shareWorkout(sessionId: sessionID, ShareWorkoutBody(visibility: visibility, note: trimmedNote))
            try await context.writer.enqueue(request, label: label)
            isShared = true
        } catch {
            writeError = error.socialAPIError
        }
    }
}
