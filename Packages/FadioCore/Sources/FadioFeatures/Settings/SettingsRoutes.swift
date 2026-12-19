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

    /// Rappels (sur cet iPhone, refonte).
    case reminders
    /// Suivi du cycle (sur cet iPhone, refonte).
    case cycle
    /// Mode vacances (sur cet iPhone, refonte).
    case vacation
    /// Imports d'historique : MyFitnessPal, Hevy (refonte).
    case imports
}
