import Foundation
import Observation

/// Une nouvelle publication : quelques mots, une séance si on veut, et qui la voit.
@MainActor
@Observable
public final class NewPostModel {
    public var text = ""
    public var visibility: SocialVisibility = .friends
    public var session: WorkoutSession?
    /// Les dernières séances terminées, à joindre.
    public private(set) var recentSessions: Loadable<[WorkoutSession]> = .idle
    public private(set) var isPublished = false
    public private(set) var isSending = false
    public var writeError: APIError?

    public static let textLimit = 2_000
    static let historyDays = 30

    private let context: FadioContext

    public init(context: FadioContext) {
        self.context = context
    }

    public var trimmedText: String { text.trimmingCharacters(in: .whitespacesAndNewlines) }
    /// Le mot d'une séance partagée est plus court (règle du serveur).
    public var limit: Int { session == nil ? Self.textLimit : ShareWorkoutModel.noteLimit }
    public var canPublish: Bool {
        !isSending && !isPublished && trimmedText.count <= limit && (session != nil || !trimmedText.isEmpty)
    }

    public func load() async {
        recentSessions.startLoading()
        let today = context.today
        let query = WorkoutSessionQuery(status: .completed, from: today.adding(days: -Self.historyDays), to: today, limit: 20)
        let page: Loadable<WorkoutSessionPage> = await context.reader.load(Endpoints.workoutSessions(query), previous: .idle)
        recentSessions = page.map(\.sessions)
    }

    /// Part tout de suite, ou dès le retour du réseau (file d'envoi).
    public func publish(label: String? = nil) async {
        guard canPublish else { return }
        isSending = true
        defer { isSending = false }
        do {
            let request: APIRequest
            if let session {
                request = try Endpoints.shareWorkout(sessionId: session.id,
                                                     ShareWorkoutBody(visibility: visibility, note: trimmedText.isEmpty ? nil : trimmedText))
            } else {
                request = try Endpoints.createPost(CreatePostBody(content: trimmedText, visibility: visibility))
            }
            try await context.writer.enqueue(request, label: label)
            isPublished = true
        } catch {
            writeError = error.socialAPIError
        }
    }
}
