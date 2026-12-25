import Foundation

// Calculs d'aide en séance (refonte, lot 3) : disques, 1RM estimé, échauffement, charge suggérée,
// RPE et activités estimées. Purs, sans SwiftUI : les vues composent le texte.
// Les records, la progression et les totaux de séance restent ceux du serveur.

/// Le calculateur de disques : ce qu'il faut charger de chaque côté de la barre.
public struct PlateCalculator: Equatable, Sendable {
    /// Les disques du commerce, du plus lourd au plus léger (kg).
    public static let standardPlates: [Double] = [25, 20, 15, 10, 5, 2.5, 1.25]
    /// Les barres proposées (kg).
    public static let bars: [Double] = [20, 15, 10]

    public var barKg: Double
    /// Les disques disponibles (un nombre illimité de paires de chaque).
    public var plates: [Double]

    public init(barKg: Double = 20, plates: [Double] = PlateCalculator.standardPlates) {
        self.barKg = max(0, barKg)
        self.plates = plates.filter { $0 > 0 }.sorted(by: >)
    }

    public struct Loading: Equatable, Sendable {
        /// Les disques d'UN côté, du plus lourd au plus léger.
        public var perSide: [Double]
        /// Ce qu'il manque par côté pour atteindre la charge visée (0 si exact).
        public var missingPerSideKg: Double
        /// La charge réellement montée (barre + disques).
        public var totalKg: Double

        public var isExact: Bool { missingPerSideKg < 0.001 }
    }

    /// Glouton du plus lourd au plus léger, au plus proche par défaut (jamais au-dessus de la cible).
    public func loading(for targetKg: Double) -> Loading {
        var remaining = max(0, (targetKg - barKg) / 2)
        var perSide: [Double] = []
        for plate in plates {
            while remaining >= plate - 0.0001 {
                perSide.append(plate)
                remaining -= plate
            }
        }
        let rounded = (remaining * 1000).rounded() / 1000
        let loaded = perSide.reduce(0, +)
        return Loading(perSide: perSide, missingPerSideKg: max(0, rounded), totalKg: barKg + loaded * 2)
    }

    /// Garde une liste de disques sous forme de texte (« 25,20,10 ») pour `@AppStorage`.
    public static func encode(_ plates: [Double]) -> String {
        plates.sorted(by: >).map { String($0) }.joined(separator: ",")
    }

    public static func decode(_ text: String) -> [Double] {
        let values = text.split(separator: ",").compactMap { Double($0.trimmingCharacters(in: .whitespaces)) }.filter { $0 > 0 }
        return values.isEmpty ? standardPlates : values.sorted(by: >)
    }
}

/// 1RM estimé (formule d'Epley, la même que le serveur FitTrack). Sert à l'affichage d'une série
/// saisie sur l'iPhone ; les 1RM de la progression viennent du serveur.
public enum OneRepMax {
    public static func epley(weightKg: Double, reps: Int) -> Double {
        guard weightKg > 0, reps > 0 else { return 0 }
        if reps == 1 { return weightKg }
        return ((weightKg * (1 + Double(reps) / 30)) * 10).rounded() / 10
    }
}

/// Un palier d'échauffement.
public struct WarmupStep: Equatable, Sendable {
    public var weightKg: Double
    public var reps: Int
    /// Part de la charge de travail (0,4 = 40 %).
    public var fraction: Double
    public var restSec: Double
}

/// L'échauffement calculé pour une charge de travail : 40 % × 10, 60 % × 6, 80 % × 3, repos 45 s.
public enum WarmupPlan {
    public static let ladder: [(fraction: Double, reps: Int)] = [(0.4, 10), (0.6, 6), (0.8, 3)]

    /// `increment` : le pas de charge disponible (2,5 kg à la barre, 2 kg aux haltères).
    /// `minimumKg` : la charge la plus légère (barre vide, plus petit haltère).
    public static func steps(forWorkingWeight weightKg: Double, increment: Double = 2.5, minimumKg: Double = 0) -> [WarmupStep] {
        guard weightKg > 0, increment > 0 else { return [] }
        var result: [WarmupStep] = []
        for step in ladder {
            let raw = weightKg * step.fraction
            let rounded = max(minimumKg, max(increment, (raw / increment).rounded() * increment))
            // Un palier qui atteint la charge de travail n'est plus un échauffement.
            guard rounded < weightKg else { continue }
            if let last = result.last, last.weightKg >= rounded { continue }
            result.append(WarmupStep(weightKg: rounded, reps: step.reps, fraction: step.fraction, restSec: 45))
        }
        return result
    }
}

/// La charge à proposer pour la prochaine série, d'après la dernière fois (double progression).
public struct LoadSuggestion: Equatable, Sendable {
    public enum Reason: Equatable, Sendable {
        /// Toutes les séries au haut de la fourchette : on alourdit.
        case topOfRange
        /// On garde la charge et on vise une répétition de plus.
        case addRep
        /// Rien à comparer : on reprend la dernière fois.
        case repeatLast
        /// La fatigue se voit : une séance plus légère.
        case lighter
        /// La séance plus légère est faite : on revient à la charge d'avant.
        case comeBack
    }

    public var weightKg: Double
    public var reps: Int
    public var reason: Reason

    /// - Parameters:
    ///   - lastWeightKg / lastReps : la meilleure série de la dernière fois.
    ///   - target : la cible du programme (fourchette de répétitions).
    ///   - increment : le pas de charge (2,5 kg barre, 2 kg haltères).
    public static func next(lastWeightKg: Double?, lastReps: Int?, target: SetTarget?, increment: Double = 2.5) -> LoadSuggestion? {
        guard let weight = lastWeightKg, weight > 0, let reps = lastReps, reps > 0 else { return nil }
        guard let target, let top = target.maximumReps else {
            return LoadSuggestion(weightKg: weight, reps: reps, reason: .repeatLast)
        }
        if reps >= top {
            let low = target.minimumReps ?? top
            return LoadSuggestion(weightKg: ((weight + increment) * 100).rounded() / 100, reps: low, reason: .topOfRange)
        }
        return LoadSuggestion(weightKg: weight, reps: reps + 1, reason: .addRep)
    }

    /// La même, en tenant compte d'une charge qui bloque. Le haut de la fourchette atteint reste un progrès : on alourdit.
    public static func next(after previous: LivePrevious, target: SetTarget?, increment: Double = 2.5) -> LoadSuggestion? {
        let usual = next(lastWeightKg: previous.weightKg, lastReps: previous.reps, target: target, increment: increment)
        guard let trend = previous.trend else { return usual }
        if trend.kind == .comeBack { return LoadSuggestion(weightKg: trend.stalledKg, reps: trend.reps, reason: .comeBack) }
        if usual?.reason == .topOfRange { return usual }
        switch trend.kind {
        case .push: return LoadSuggestion(weightKg: trend.stalledKg, reps: trend.reps + 1, reason: .addRep)
        case .tired: return LoadSuggestion(weightKg: trend.lighterKg, reps: trend.reps, reason: .lighter)
        case .change, .comeBack: return usual
        }
    }
}

/// L'échelle RPE proposée en séance (6 à 10) et les répétitions en réserve correspondantes.
public enum RPEScale {
    public static let values: [Int] = [6, 7, 8, 9, 10]

    /// Répétitions encore possibles : 10 → 0, 9 → 1, 8 → 2, 7 → 3, 6 → 4 et plus.
    public static func repsInReserve(_ rpe: Int) -> Int {
        max(0, 10 - min(10, max(6, rpe)))
    }
}
