import Foundation
import Observation

/// La fiche d'un exercice (refonte, lot 3) : technique, progression, historique, réglages.
///
/// Une seule lecture : `GET /workouts/progression/exercises/:id` rend l'exercice complet (avec ses
/// consignes multilingues), les points par séance et les records. Le catalogue gardé sur l'iPhone
/// sert de premier affichage (nom, muscles, dessin) en attendant, et hors ligne.
@MainActor
@Observable
public final class ExerciseDetailModel {
    public enum Tab: String, CaseIterable, Hashable, Sendable {
        case technique, progress, history, settings
    }

    public private(set) var progression: Loadable<ExerciseProgression> = .idle
    /// Les records de l'exercice (joints à la progression, sinon lus à part).
    public private(set) var records: [PersonalRecord] = []
    public let exerciseId: String
    /// L'exercice du catalogue, s'il est connu.
    public let catalogExercise: Exercise?

    private let context: FadioContext

    public init(context: FadioContext, exerciseId: String, catalogExercise: Exercise? = nil) {
        self.context = context
        self.exerciseId = exerciseId
        self.catalogExercise = catalogExercise
    }

    public func load() async {
        // Un exercice perso créé hors ligne n'existe pas encore côté serveur.
        guard LocalID(rawValue: exerciseId) == nil else {
            progression = .loaded(ExerciseProgression(exerciseId: exerciseId, exercise: catalogExercise, points: []), isStale: true)
            return
        }
        progression.startLoading()
        progression = await context.reader.load(Endpoints.exerciseProgression(exerciseId, limit: 60), previous: progression)
        if let joined = progression.value?.records, !joined.isEmpty {
            records = joined
        } else if let list: Fresh<PersonalRecordList> = try? await context.reader.fetch(Endpoints.personalRecords(exerciseId: exerciseId, limit: 20)) {
            records = list.value.records
        }
        if let trends = await LoadTrend.load(reader: context.reader, today: context.today) { loadTrend = trends[exerciseId] }
    }

    /// L'exercice le plus complet connu : celui de la progression (avec consignes), sinon le catalogue.
    public var exercise: Exercise? {
        guard var full = progression.value?.exercise else { return catalogExercise }
        // L'étiquette perso et la clé du catalogue gardé (pour le dessin) complètent une réponse partielle.
        if full.label == nil { full.label = catalogExercise?.label }
        if full.key == nil { full.key = catalogExercise?.key }
        return full
    }

    public func technique(languages: [String]) -> ExerciseTechnique? {
        exercise.map { ExerciseTechnique(exercise: $0, languages: languages) }
    }

    /// Points datés, du plus ancien au plus récent.
    public var chartPoints: [ProgressionPoint] {
        (progression.value?.points ?? []).filter { $0.day != nil }.sorted { $0.day! < $1.day! }
    }

    /// Les séances, de la plus récente à la plus ancienne (onglet Historique).
    public var history: [ProgressionPoint] { chartPoints.reversed() }

    public var sessionCount: Int { progression.value?.points.count ?? 0 }

    /// Meilleur 1RM estimé (valeur serveur).
    public var bestOneRepMaxKg: Double? { progression.value?.bestEstimatedOneRepMaxKg }

    /// Charge la plus lourde soulevée (valeur serveur).
    public var maxWeightKg: Double? { progression.value?.points.compactMap(\.bestWeightKg).max() }

    /// Écart du 1RM estimé entre la première et la dernière séance de la courbe.
    public var oneRepMaxChangeKg: Double? {
        let values = chartPoints.compactMap(\.estimatedOneRepMaxKg).filter { $0 > 0 }
        guard let first = values.first, let last = values.last, values.count > 1 else { return nil }
        return ((last - first) * 10).rounded() / 10
    }

    /// La charge qui bloque, ou à laquelle revenir.
    public private(set) var loadTrend: LoadTrend?

    /// La séance d'un record (pour le marquer dans l'historique).
    public func record(forSession sessionId: String?) -> PersonalRecord? {
        guard let sessionId else { return nil }
        return records.first { $0.sessionId == sessionId }
    }
}
