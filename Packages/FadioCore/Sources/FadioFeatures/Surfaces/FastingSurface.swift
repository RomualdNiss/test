import Foundation

/// Ce que lit le widget Jeûne.
public struct FastingWidgetSnapshot: Codable, Equatable, Sendable {
    public static let fileName = "fasting-widget.json"

    public var session: FastingSession?
    public var plan: FastingPlan

    public init(session: FastingSession? = nil, plan: FastingPlan = .sixteenEight) {
        self.session = session
        self.plan = plan
    }

    public static func file(in directory: URL) -> SurfaceFile<FastingWidgetSnapshot> {
        SurfaceFile(directory: directory, name: fileName)
    }
}

/// Quand montrer le jeûne sur l'écran verrouillé. iOS arrête une activité en direct au bout de 8 heures ;
/// un jeûne en dure 14 à 18. Il y en a donc deux : une au départ, une pour les dernières heures.
public enum FastingActivityPlan {
    public static let maxDuration: TimeInterval = 8 * 3_600
    static let finalStretch: TimeInterval = 3 * 3_600

    /// Faut-il montrer une activité maintenant ? Non si le jeûne est déjà au but.
    public static func shouldStart(_ session: FastingSession, now: Date) -> Bool {
        session.end == nil && session.targetEnd > now
    }

    /// Le début de la deuxième activité ; nil si la première, lancée maintenant, va jusqu'au bout.
    public static func finalStart(_ session: FastingSession, now: Date) -> Date? {
        let firstEnd = now.addingTimeInterval(maxDuration)
        guard session.targetEnd > firstEnd else { return nil }
        return max(firstEnd, session.targetEnd.addingTimeInterval(-finalStretch))
    }
}
