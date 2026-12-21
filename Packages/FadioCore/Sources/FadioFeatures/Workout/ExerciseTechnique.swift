import Foundation

// La fiche « Technique » d'un exercice (refonte, lot 3) : consignes du catalogue FitTrack dans la
// langue de l'iPhone, muscles, et l'animation à montrer (GIF validé du FADIO Studio embarqué, sinon
// `gifUrl` du catalogue).

/// Les consignes d'un exercice, prêtes à afficher.
public struct ExerciseTechnique: Equatable, Sendable {
    /// Étapes numérotées.
    public var steps: [String]
    /// Consigne en un bloc, quand il n'y a pas d'étapes.
    public var text: String?
    public var primaryMuscles: [String]
    public var secondaryMuscles: [String]
    public var equipment: String?
    /// Crédit des médias du catalogue (`attribution`).
    public var attribution: String?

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
        attribution = exercise.attribution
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

/// Les GIF validés du FADIO Studio embarqués dans l'app (`Fadio/Resources/Exercises/`), décrits par
/// `exercise-gifs.json` (écrit par `scripts/import-studio-gifs.py`, seulement pour les versions validées).
public struct ExerciseMediaIndex: Equatable, Sendable {
    public struct Entry: Codable, Equatable, Sendable {
        /// L'identifiant du Studio (« 0313 ») : nom du fichier `<id>.gif`.
        public var id: String
        /// Le nom anglais du jeu de données (« dumbbell hammer curl »).
        public var name: String?
        public var target: String?
        public var secondaryMuscles: [String]?

        public init(id: String, name: String? = nil, target: String? = nil, secondaryMuscles: [String]? = nil) {
            self.id = id
            self.name = name
            self.target = target
            self.secondaryMuscles = secondaryMuscles
        }

        private enum CodingKeys: String, CodingKey {
            case id, name, target
            case secondaryMuscles = "secondary_muscles"
        }
    }

    public var entries: [Entry]

    public init(entries: [Entry] = []) {
        self.entries = entries
    }

    /// Lit le manifeste ; un fichier absent ou illisible donne un index vide (aucun GIF embarqué).
    public init(data: Data?) {
        guard let data, let list = try? JSONDecoder().decode([Entry].self, from: data) else {
            entries = []
            return
        }
        entries = list
    }

    /// Le GIF embarqué d'un exercice (identifiant du Studio), ou nil.
    ///
    /// Correspondance, dans l'ordre : clé `gv-0313` du catalogue, fichier `…/0313-xxxx.gif` de `gifUrl`,
    /// puis nom anglais identique (le Studio ne garantit pas que son identifiant soit la clé de production).
    public func mediaID(for exercise: Exercise) -> String? {
        guard !entries.isEmpty else { return nil }
        let ids = Set(entries.map(\.id))
        for candidate in Self.candidateIDs(exercise) where ids.contains(candidate) {
            return candidate
        }
        let names = [exercise.nameEn, exercise.name].compactMap { $0.map(Self.normalize) }
        return entries.first { entry in
            guard let name = entry.name.map(Self.normalize), !name.isEmpty else { return false }
            return names.contains(name)
        }?.id
    }

    /// Les identifiants du jeu de données qu'on peut lire dans la clé et l'URL du GIF.
    static func candidateIDs(_ exercise: Exercise) -> [String] {
        var result: [String] = []
        if let key = exercise.key?.lowercased(), key.hasPrefix("gv-") {
            let digits = key.dropFirst(3).prefix { $0.isNumber }
            if !digits.isEmpty { result.append(String(digits)) }
        }
        if let url = exercise.gifUrl {
            let file = url.split(separator: "/").last.map(String.init) ?? url
            let digits = file.prefix { $0.isNumber }
            if !digits.isEmpty { result.append(String(digits)) }
        }
        return result
    }

    static func normalize(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
            .split(whereSeparator: { !$0.isLetter && !$0.isNumber })
            .joined(separator: " ")
    }
}
