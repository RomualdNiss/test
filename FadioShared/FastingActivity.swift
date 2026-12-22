import Foundation
import FadioFeatures
#if canImport(ActivityKit)
import ActivityKit

/// Le jeûne en cours sur l'écran verrouillé et dans la Dynamic Island (`FadioWidgets/FastingWidgets.swift`).
/// Le compte à rebours avance seul : rien à envoyer pendant le jeûne.
struct FastingActivityAttributes: ActivityAttributes {
    typealias ContentState = FastingSession
}
#endif

/// Ce que Siri annonce quand un jeûne commence (ou est déjà en cours).
struct FastingStart {
    var session: FastingSession
    var wasRunning: Bool
}
