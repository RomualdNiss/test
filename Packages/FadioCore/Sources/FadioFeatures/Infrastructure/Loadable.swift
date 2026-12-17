import Foundation

/// L'état d'une donnée lue : les quatre états exigés partout (chargement, vide, erreur, hors ligne).
/// « Vide » se lit sur la valeur chargée ; « hors ligne » = `isStale` (valeur du cache).
public enum Loadable<Value> {
    case idle
    case loading(previous: Value?)
    case loaded(Value, isStale: Bool)
    case failed(APIError, previous: Value?)

    public var value: Value? {
        switch self {
        case .idle: return nil
        case .loading(let previous): return previous
        case .loaded(let value, _): return value
        case .failed(_, let previous): return previous
        }
    }

    public var isLoading: Bool {
        if case .loading = self { return true }
        return false
    }

    public var error: APIError? {
        if case .failed(let error, _) = self { return error }
        return nil
    }

    /// Vrai si l'on montre une valeur du cache (hors ligne), ou une ancienne valeur après un échec temporaire.
    public var isStale: Bool {
        switch self {
        case .loaded(_, let stale): return stale
        case .failed(let error, let previous): return previous != nil && error.isTemporary
        case .idle, .loading: return false
        }
    }

    /// Passe en chargement en gardant ce qu'on montrait.
    public mutating func startLoading() {
        self = .loading(previous: value)
    }

    public func map<T>(_ transform: (Value) -> T) -> Loadable<T> {
        switch self {
        case .idle: return .idle
        case .loading(let previous): return .loading(previous: previous.map(transform))
        case .loaded(let value, let stale): return .loaded(transform(value), isStale: stale)
        case .failed(let error, let previous): return .failed(error, previous: previous.map(transform))
        }
    }
}

extension Loadable: Equatable where Value: Equatable {}
extension Loadable: Sendable where Value: Sendable {}
