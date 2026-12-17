import Foundation

/// Le catalogue d'exercices gardé sur l'iPhone avec son ETag.
///
/// On le redemande avec `If-None-Match` : un 304 (sans corps) veut dire « rien n'a changé »,
/// on garde alors ce qu'on a. Pur et `Codable` : l'app décide où l'enregistrer.
public struct ExerciseCatalogStore: Codable, Equatable, Sendable {
    public enum Update: Equatable, Sendable {
        /// 304 : le catalogue gardé est à jour.
        case unchanged
        /// Nouveau corps reçu et gardé.
        case replaced
    }

    public enum Failure: Error, Equatable, Sendable {
        /// 304 reçu alors qu'on n'avait rien en cache (ne devrait pas arriver).
        case notModifiedWithoutCache
        /// Statut inattendu.
        case unexpectedStatus(Int)
    }

    public let query: ExerciseQuery.Stored
    public private(set) var etag: String?
    public private(set) var body: Data?
    public private(set) var updatedAt: Date?

    public init(query: ExerciseQuery = ExerciseQuery()) {
        self.query = ExerciseQuery.Stored(query)
    }

    /// La requête à envoyer : avec `If-None-Match` si on a déjà un catalogue.
    public var request: APIRequest {
        Endpoints.exercises(query.value, etag: body == nil ? nil : etag)
    }

    /// Les exercices gardés (vide si rien n'est encore arrivé ou si le corps est illisible).
    public var exercises: [Exercise] {
        guard let body else { return [] }
        return (try? JSONCoding.decoder.decode(ExerciseCatalogPage.self, from: body))?.exercises ?? []
    }

    /// Intègre la réponse du serveur.
    @discardableResult
    public mutating func apply(_ response: HTTPResponse, at date: Date = Date()) throws -> Update {
        switch response.status {
        case 304:
            guard body != nil else { throw Failure.notModifiedWithoutCache }
            updatedAt = date
            if let newTag = response.headers["etag"] { etag = newTag }
            return .unchanged
        case 200..<300:
            // On vérifie que le corps se lit avant de remplacer ce qu'on a.
            _ = try JSONCoding.decoder.decode(ExerciseCatalogPage.self, from: response.body)
            body = response.body
            etag = response.headers["etag"]
            updatedAt = date
            return .replaced
        default:
            throw Failure.unexpectedStatus(response.status)
        }
    }
}

public extension ExerciseQuery {
    /// Forme enregistrable d'une requête de catalogue.
    struct Stored: Codable, Equatable, Sendable {
        public var text: String?
        public var category: String?
        public var scope: String?
        public var includeArchived: Bool
        public var limit: Int?

        public init(_ query: ExerciseQuery) {
            text = query.text
            category = query.category?.rawValue
            scope = query.scope?.rawValue
            includeArchived = query.includeArchived
            limit = query.limit
        }

        public var value: ExerciseQuery {
            ExerciseQuery(text: text, category: category.flatMap(ExerciseCategory.init(rawValue:)),
                          scope: scope.flatMap(ExerciseQuery.Scope.init(rawValue:)), includeArchived: includeArchived, limit: limit)
        }
    }
}
