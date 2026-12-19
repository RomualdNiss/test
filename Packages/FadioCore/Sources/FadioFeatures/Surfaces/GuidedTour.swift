import Foundation
import Observation

/// Une étape de la visite guidée (prototype : `TOUR`).
public enum GuidedTourStep: String, CaseIterable, Sendable {
    /// Les objectifs du jour, en haut d'Aujourd'hui.
    case goals
    /// L'accessoire du bas : panneau d'actions et barre Fadio.
    case actions
    /// Les quatre onglets.
    case tabs
    /// L'avatar, qui ouvre le profil.
    case profile

    /// La pose de la mascotte (mêmes noms que `MascotPose` dans l'app).
    public var mascotName: String {
        switch self {
        case .goals: return "hello"
        case .actions: return "tip"
        case .tabs: return "letsgo"
        case .profile: return "thumbs"
        }
    }

    /// Où se trouve l'élément montré : en haut ou en bas de l'écran (la carte se place à l'opposé).
    public var isNearBottom: Bool {
        switch self {
        case .goals, .profile: return false
        case .actions, .tabs: return true
        }
    }
}

/// La visite guidée courte, montrée une seule fois sur cet iPhone, juste après l'onboarding.
/// Elle peut être revue à la demande (Profil › Réglages).
@MainActor
@Observable
public final class GuidedTour {
    /// L'étape montrée ; nil quand la visite est fermée.
    public private(set) var step: GuidedTourStep?

    private let store: SurfacesMemoryStoring
    static let pendingKey = "surfaces.tour.pending"
    static let seenKey = "surfaces.tour.seen"

    public init(store: SurfacesMemoryStoring) {
        self.store = store
    }

    public static var steps: [GuidedTourStep] { GuidedTourStep.allCases }

    /// Déjà vue (ou passée) sur cet iPhone.
    public var hasBeenSeen: Bool { store.string(for: Self.seenKey) != nil }

    /// L'onboarding vient de se terminer : la visite partira à l'arrivée sur l'accueil.
    public func scheduleAfterOnboarding() {
        guard !hasBeenSeen else { return }
        store.setString("1", for: Self.pendingKey)
    }

    /// Vrai si la visite attend d'être montrée.
    public var isPending: Bool { store.string(for: Self.pendingKey) != nil && !hasBeenSeen }

    /// Montre la visite si elle attend. Rend vrai si elle démarre.
    @discardableResult
    public func startIfPending() -> Bool {
        guard step == nil, isPending else { return false }
        step = Self.steps.first
        return true
    }

    /// Revoir la visite (à la demande, même déjà vue).
    public func replay() {
        step = Self.steps.first
    }

    public var index: Int {
        guard let step, let index = Self.steps.firstIndex(of: step) else { return 0 }
        return index
    }

    public var count: Int { Self.steps.count }
    public var isLastStep: Bool { step == Self.steps.last }

    /// Étape suivante ; après la dernière, la visite se ferme et ne revient plus.
    public func next() {
        guard step != nil else { return }
        if isLastStep {
            finish()
        } else {
            step = Self.steps[index + 1]
        }
    }

    /// Passer : la visite se ferme et ne revient plus.
    public func finish() {
        step = nil
        store.setString(nil, for: Self.pendingKey)
        store.setString("1", for: Self.seenKey)
    }
}

/// Les espaces de l'app qu'on ouvre à la voix (Siri, Raccourcis) : les quatre onglets et le profil.
public enum SurfaceSection: String, CaseIterable, Sendable {
    case today
    case training
    case nutrition
    case social
    case profile

    public var link: DeepLink {
        switch self {
        case .today: return .today
        case .training: return .training
        case .nutrition: return .nutrition
        case .social: return .social
        case .profile: return .profile
        }
    }

    /// Clé du nom de l'espace (catalogue de textes).
    public var titleKey: String { "surfaces.section." + rawValue }

    /// Le symbole SF de l'onglet (le même que dans la barre d'onglets).
    public var symbolName: String {
        switch self {
        case .today: return "sun.max.fill"
        case .training: return "dumbbell.fill"
        case .nutrition: return "fork.knife"
        case .social: return "person.2.fill"
        case .profile: return "person.crop.circle.fill"
        }
    }
}
