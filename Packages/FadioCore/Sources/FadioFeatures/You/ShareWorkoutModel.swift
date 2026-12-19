import Foundation
import Observation

/// Partager une séance terminée : dans le fil (un mot, une visibilité, puis la file s'en charge),
/// ou en image (story ou carré, logo FADIO en haut à gauche) via la feuille de partage d'iOS.
@MainActor
@Observable
public final class ShareWorkoutModel {
    public private(set) var session: Loadable<WorkoutSession?> = .idle
    /// Les records battus pendant cette séance (selon le serveur) ; vide hors ligne.
    public private(set) var records: [PersonalRecord] = []
    public var note = ""
    public var visibility: SocialVisibility = .friends
    public private(set) var isShared = false
    public var writeError: APIError?

    /// Format et style de l'image ; le dernier choix est gardé sur l'iPhone.
    public var format: ShareImageFormat {
        get { chosenFormat }
        set {
            chosenFormat = newValue
            preferences?.format = newValue
        }
    }
    public var style: ShareImageStyle {
        get { chosenStyle }
        set {
            chosenStyle = newValue
            preferences?.style = newValue
        }
    }
    private var chosenFormat: ShareImageFormat
    private var chosenStyle: ShareImageStyle

    /// Longueur maximale du mot (l'écran compte les caractères).
    public static let noteLimit = 500

    public let sessionID: String
    private let context: FadioContext
    private let preferences: ShareImagePreferences?

    public init(sessionID: String, context: FadioContext, preferences: ShareImagePreferences? = nil) {
        self.sessionID = sessionID
        self.context = context
        self.preferences = preferences
        chosenFormat = preferences?.format ?? .story
        chosenStyle = preferences?.style ?? .gradient
    }

    public func load() async {
        session.startLoading()
        let result: Loadable<WorkoutSessionEnvelope> = await context.reader.load(Endpoints.workoutSession(sessionID), previous: .idle)
        switch result {
        case .loaded(let envelope, let stale): session = .loaded(envelope.session, isStale: stale)
        case .failed(let error, _): session = .failed(error, previous: session.value)
        default: break
        }
        // Les records de la séance : un plus pour l'image, jamais bloquant.
        if let list: Fresh<PersonalRecordList> = try? await context.reader.fetch(Endpoints.personalRecords(limit: 50)) {
            records = list.value.records.filter { $0.sessionId == sessionID }
        }
    }

    /// Le contenu de l'image partagée (séance, ou séance avec record).
    public var card: ShareCardContent {
        ShareCardContent.workout(session: session.value ?? nil, records: records)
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
