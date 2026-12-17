import Foundation

/// Les deux exports : le journal, ou tout le compte (sauvegarde restaurable par `/import-full`).
public enum ExportKind: String, CaseIterable, Sendable {
    case journal
    case full

    public var path: String {
        switch self {
        case .journal: return "/export"
        case .full: return "/export-full"
        }
    }

    /// Nom de fichier proposé quand le serveur n'en donne pas : `fadio-journal-2026-12-17.json`.
    public func suggestedFilename(on day: DayKey) -> String {
        "fadio-\(rawValue)-\(day.rawValue).json"
    }
}

public enum ExportFile {
    /// Le nom de fichier d'un en-tête `Content-Disposition` (`attachment; filename="x.json"`), nettoyé
    /// pour ne garder qu'un nom simple (aucun dossier, aucun caractère de contrôle).
    public static func filename(contentDisposition: String?) -> String? {
        guard let header = contentDisposition else { return nil }
        for part in header.split(separator: ";") {
            let pair = part.split(separator: "=", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces) }
            guard pair.count == 2, pair[0].lowercased() == "filename" else { continue }
            var value = pair[1]
            if value.hasPrefix("\""), value.hasSuffix("\""), value.count >= 2 {
                value = String(value.dropFirst().dropLast())
            }
            return sanitized(value)
        }
        return nil
    }

    /// Le nom à utiliser pour enregistrer une réponse d'export.
    public static func filename(for response: HTTPResponse, kind: ExportKind, on day: DayKey) -> String {
        filename(contentDisposition: response.headers["content-disposition"]) ?? kind.suggestedFilename(on: day)
    }

    static func sanitized(_ name: String) -> String? {
        let last = name.split(whereSeparator: { $0 == "/" || $0 == "\\" }).last.map(String.init) ?? ""
        let cleaned = String(last.unicodeScalars.filter { !CharacterSet.controlCharacters.contains($0) })
            .trimmingCharacters(in: .whitespaces)
        guard !cleaned.isEmpty, cleaned != ".", cleaned != ".." else { return nil }
        return cleaned
    }
}

/// Réponse de `/import/validate`, `/import`, `/import-full` et `/load-sample` (non documentée) :
/// compteurs et messages, au mieux.
public struct ImportResult: Decodable, Equatable, Sendable {
    public var ok: Bool?
    public var valid: Bool?
    public var duplicate: Bool
    /// Nombre d'éléments importés (ou importables, pour une vérification).
    public var imported: Int?
    public var skipped: Int?
    public var errors: [String]
    public var warnings: [String]
    public var raw: JSONValue

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: LooseKey.self)
        raw = (try? JSONValue(from: decoder)) ?? .null
        ok = c.loose(Bool.self, "ok", "success")
        valid = c.loose(Bool.self, "valid", "isValid")
        duplicate = c.loose(Bool.self, "duplicate") ?? false
        imported = c.looseInt("imported", "count", "entries", "importedCount", "total", "inserted")
        skipped = c.looseInt("skipped", "ignored", "skippedCount")
        errors = Self.messages(c, "errors")
        warnings = Self.messages(c, "warnings")
    }

    /// Accepte `["…"]` comme `[{ message: "…" }]`.
    private static func messages(_ c: KeyedDecodingContainer<LooseKey>, _ key: String) -> [String] {
        if let strings = c.loose([String].self, key) { return strings }
        guard let objects = c.loose([JSONValue].self, key) else { return [] }
        return objects.compactMap {
            if case .object(let dict) = $0 {
                for name in ["message", "error", "detail", "reason"] {
                    if case .string(let text)? = dict[name] { return text }
                }
            }
            return nil
        }
    }

    /// Vrai si le serveur n'a signalé aucune erreur.
    public var succeeded: Bool {
        errors.isEmpty && ok != false && valid != false
    }
}
