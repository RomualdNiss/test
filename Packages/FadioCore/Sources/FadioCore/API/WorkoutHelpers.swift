import Foundation

/// Tri des exercices et des séries pour l'affichage.
public enum WorkoutOrdering {
    /// Trie par `key` croissant, de façon stable : à valeur égale, l'ordre reçu est gardé.
    /// Les éléments sans valeur passent après, dans l'ordre reçu.
    public static func sorted<T>(_ items: [T], by key: KeyPath<T, Int?>) -> [T] {
        items.enumerated()
            .sorted { lhs, rhs in
                switch (lhs.element[keyPath: key], rhs.element[keyPath: key]) {
                case let (l?, r?): return l != r ? l < r : lhs.offset < rhs.offset
                case (.some, .none): return true
                case (.none, .some): return false
                case (.none, .none): return lhs.offset < rhs.offset
                }
            }
            .map(\.element)
    }
}

/// La cible d'un exercice de programme, en valeurs typées : l'écran compose le texte
/// (« 3 × 6–10 », « 4 × 8 », « 3 × 12+ ») dans sa langue.
public struct SetTarget: Equatable, Sendable {
    public enum Reps: Equatable, Sendable {
        case none
        case exact(Int)
        case range(Int, Int)
        case atLeast(Int)
        case atMost(Int)
    }

    /// Nombre de séries (`nil` : non fixé ; une valeur négative ou nulle compte comme non fixée).
    public let sets: Int?
    public let reps: Reps

    public init(sets: Int?, reps: Reps) {
        self.sets = sets.flatMap { $0 > 0 ? $0 : nil }
        self.reps = reps
    }

    /// Lit les bornes telles que l'API les donne. Des bornes inversées sont remises dans l'ordre,
    /// des bornes négatives ignorées, et deux bornes égales donnent `exact`.
    public init(sets: Int?, repRangeMin: Int?, repRangeMax: Int?) {
        let low = repRangeMin.flatMap { $0 >= 0 ? $0 : nil }
        let high = repRangeMax.flatMap { $0 >= 0 ? $0 : nil }
        let reps: Reps
        switch (low, high) {
        case let (l?, h?): reps = l == h ? .exact(l) : .range(min(l, h), max(l, h))
        case let (l?, nil): reps = .atLeast(l)
        case let (nil, h?): reps = .atMost(h)
        case (nil, nil): reps = .none
        }
        self.init(sets: sets, reps: reps)
    }

    /// Rien à afficher.
    public var isEmpty: Bool { sets == nil && reps == .none }

    /// Borne basse des répétitions (pour proposer la première série).
    public var minimumReps: Int? {
        switch reps {
        case .none, .atMost: return nil
        case let .exact(n), let .atLeast(n): return n
        case let .range(l, _): return l
        }
    }

    /// Borne haute des répétitions (au-delà, on peut proposer d'alourdir).
    public var maximumReps: Int? {
        switch reps {
        case .none, .atLeast: return nil
        case let .exact(n), let .atMost(n): return n
        case let .range(_, h): return h
        }
    }

    /// `true` si `count` répétitions sont dans la cible (toujours `true` sans cible de répétitions).
    public func contains(reps count: Int) -> Bool {
        if let low = minimumReps, count < low { return false }
        if let high = maximumReps, count > high { return false }
        return true
    }
}
