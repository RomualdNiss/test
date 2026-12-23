import Foundation

// La fiche « Technique » d'un exercice (refonte, lot 3) : consignes du catalogue FitTrack dans la
// langue de l'iPhone, muscles, et le dessin du FADIO Studio à montrer.

/// Les consignes d'un exercice, prêtes à afficher.
public struct ExerciseTechnique: Equatable, Sendable {
    /// Étapes numérotées.
    public var steps: [String]
    /// Consigne en un bloc, quand il n'y a pas d'étapes.
    public var text: String?
    public var primaryMuscles: [String]
    public var secondaryMuscles: [String]
    public var equipment: String?

    public var isEmpty: Bool { steps.isEmpty && (text ?? "").isEmpty }

    /// - Parameter languages: les langues préférées, dans l'ordre (ex. `["fr", "en"]`).
    public init(exercise: Exercise, languages: [String]) {
        let order = Self.order(languages)
        steps = Self.pick(exercise.instructionSteps, order) ?? []
        let full = Self.pick(exercise.instructions, order)
        let short = exercise.instructionsShort?.trimmingCharacters(in: .whitespacesAndNewlines)
        if steps.isEmpty, let full, !full.isEmpty {
            // Un texte en plusieurs lignes devient des étapes.
            let lines = full.split(whereSeparator: \.isNewline).map { String($0).trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
            if lines.count > 1 {
                steps = lines.map(Self.stripNumbering)
                text = nil
            } else {
                text = full
            }
        } else {
            text = steps.isEmpty ? ((short?.isEmpty ?? true) ? nil : short) : nil
        }
        let muscles = ExerciseAlternatives.muscles(exercise)
        var primary = muscles.primary
        if primary.isEmpty, let target = exercise.target?.lowercased(), !target.isEmpty { primary = [target] }
        primaryMuscles = primary
        secondaryMuscles = muscles.secondary
        equipment = exercise.equipment
    }

    /// Les langues à essayer : celles demandées (« fr-FR » → « fr »), puis le français et l'anglais.
    static func order(_ languages: [String]) -> [String] {
        var result: [String] = []
        for code in languages + ["fr", "en"] {
            let base = String(code.lowercased().prefix { $0 != "-" && $0 != "_" })
            if !base.isEmpty && !result.contains(base) { result.append(base) }
        }
        return result
    }

    static func pick<T>(_ map: [String: T]?, _ order: [String]) -> T? {
        guard let map, !map.isEmpty else { return nil }
        for lang in order {
            if let value = map[lang] { return value }
        }
        return map.keys.sorted().first.flatMap { map[$0] }
    }

    /// « 1. Allonge-toi » → « Allonge-toi ».
    static func stripNumbering(_ line: String) -> String {
        var text = Substring(line)
        while let first = text.first, first.isNumber { text = text.dropFirst() }
        if text.count < line.count, let first = text.first, first == "." || first == ")" {
            text = text.dropFirst()
            return text.trimmingCharacters(in: .whitespaces)
        }
        return line
    }
}

/// Les dessins originaux du FADIO Studio embarqués dans l'app (`Fadio/Resources/ExerciseMedia/`), décrits par
/// `index.json` (écrit par `scripts/import-studio-media.py`).
public struct ExerciseMediaIndex: Sendable {
    public struct Entry: Codable, Equatable, Sendable {
        /// Le code du Studio (« 0313 », « F051 ») : début du nom des fichiers.
        public var id: String
        /// La clé du catalogue (« gv-0313 », « pull_up »).
        public var key: String
        /// L'identifiant de l'exercice en production.
        public var exerciseId: String
    }

    public let entries: [Entry]
    private let byExerciseID: [String: String]
    private let byKey: [String: String]

    public init(entries: [Entry] = []) {
        self.entries = entries
        byExerciseID = Dictionary(entries.map { ($0.exerciseId.lowercased(), $0.id) }, uniquingKeysWith: { first, _ in first })
        byKey = Dictionary(entries.map { ($0.key.lowercased(), $0.id) }, uniquingKeysWith: { first, _ in first })
    }

    /// Lit l'index ; un fichier absent ou illisible donne un index vide (aucun dessin).
    public init(data: Data?) {
        self.init(entries: data.flatMap { try? JSONDecoder().decode([Entry].self, from: $0) } ?? [])
    }

    /// Le code du dessin d'un exercice, ou nil (exercice perso). Correspondance exacte seulement, par identifiant puis
    /// par clé : jamais par nom, pour ne pas montrer le dessin d'un mouvement voisin.
    public func mediaID(for exercise: Exercise) -> String? {
        if let id = byExerciseID[exercise.id.lowercased()] { return id }
        guard exercise.isCustom != true, let key = exercise.key?.lowercased() else { return nil }
        return byKey[key]
    }
}
