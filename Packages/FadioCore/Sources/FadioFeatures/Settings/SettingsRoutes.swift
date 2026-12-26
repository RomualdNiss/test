// Fichier du domaine Réglages (agent Réglages). Les cas marqués CONTRAT sont utilisés par
// d'autres domaines : ne pas les renommer. Ajouter des cas est libre.

public enum SettingsSheet: Hashable, Sendable {
    /// CONTRAT : l'écran des réglages.
    case settings
    /// CONTRAT : mon objectif et mon plan (aperçu serveur puis enregistrement).
    case goalPlan
    /// CONTRAT : mon profil (identité, corps).
    case profile
    /// CONTRAT : ma clé OpenAI (analyse IA des repas, bilans rédigés).
    case openAIKey
    /// CONTRAT : Apple Santé et autres intégrations.
    case integrations
    /// CONTRAT : mes données (export, suppression du compte).
    case data

    /// Notifications : l'interrupteur général, les amis, la séance, et les rappels en sous-page.
    case notifications
    /// Rappels (sur cet iPhone, refonte).
    case reminders
    /// Suivi du cycle (sur cet iPhone, refonte).
    case cycle
    /// Mode vacances (sur cet iPhone, refonte).
    case vacation
    /// Imports d'historique : MyFitnessPal, Hevy (refonte).
    case imports
    /// Imports d'historique, la source déjà choisie (ligne Hevy ou MyFitnessPal du profil).
    case importsFrom(HistoryImportModel.Source)
    /// Une seule partie des intégrations (ligne Apple Santé, service tiers ou ChatGPT du profil).
    case integrationsSection(IntegrationsSection)
}

/// La partie des intégrations ouverte seule depuis une ligne des connexions du profil.
public enum IntegrationsSection: String, Hashable, Sendable {
    /// Apple Santé et le pont pour raccourcis.
    case appleHealth
    /// Garmin, MyFitnessPal… (« Bientôt disponible » tant que le serveur n'a pas leurs accès).
    case services
    /// Un seul service tiers (ligne Garmin ou MyFitnessPal du profil), montré même si le serveur ne l'annonce pas.
    case garmin
    case myFitnessPal
    /// Les connexions ChatGPT (connecteur MCP).
    case chatGPT

    /// La partie d'un service tiers ; nil pour Apple Santé (sa propre partie).
    public init?(provider: IntegrationProvider) {
        switch provider {
        case .appleHealth: return nil
        case .garmin: self = .garmin
        case .myFitnessPal: self = .myFitnessPal
        }
    }

    /// Le service tiers de cette partie, s'il n'y en a qu'un.
    public var provider: IntegrationProvider? {
        switch self {
        case .garmin: return .garmin
        case .myFitnessPal: return .myFitnessPal
        case .appleHealth, .services, .chatGPT: return nil
        }
    }
}
