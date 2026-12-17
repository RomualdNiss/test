import Foundation
import Observation

/// Mes données : exporter (journal ou compte complet) et importer après vérification. En ligne.
@MainActor
@Observable
public final class DataModel {
    public enum ImportKind: String, CaseIterable, Sendable {
        /// Des journées (`/import`).
        case journal
        /// Une sauvegarde complète issue de l'export complet (`/import-full`).
        case full
    }

    public enum ImportState: Equatable, Sendable {
        case idle
        case validating
        /// Vérifié, rien n'est encore écrit : l'utilisateur confirme.
        case validated(ImportResult)
        case importing
        case imported(ImportResult)
        case failed(APIError)
    }

    /// Le fichier exporté, prêt à partager.
    public private(set) var exportedFile: URL?
    public private(set) var exporting: ExportKind?
    public private(set) var exportError: APIError?
    public private(set) var importState: ImportState = .idle
    public private(set) var importKind: ImportKind = .journal
    private var pendingFile: Data?
    /// Une clé par fichier : si l'import est relancé, le serveur ne le rejoue pas deux fois.
    private var importKey = UUID().uuidString
    private let directory: URL

    /// Plus gros fichier accepté à l'import.
    public nonisolated static let maxImportBytes = 20 * 1024 * 1024

    public init(directory: URL = FileManager.default.temporaryDirectory.appendingPathComponent("fadio-export", isDirectory: true)) {
        self.directory = directory
    }

    // MARK: Export

    public func export(_ kind: ExportKind, today: DayKey, using reader: CachingReader) async {
        exporting = kind
        exportError = nil
        defer { exporting = nil }
        do {
            let response = try await reader.sendLive(Endpoints.export(kind))
            let name = ExportFile.filename(for: response, kind: kind, on: today)
            try? FileManager.default.removeItem(at: directory)
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let url = directory.appendingPathComponent(name)
            try response.body.write(to: url, options: .atomic)
            exportedFile = url
        } catch {
            exportError = error.settingsAPIError
        }
    }

    /// Efface le fichier temporaire (il contient tout le journal).
    public func cleanUpExport() {
        if let exportedFile { try? FileManager.default.removeItem(at: exportedFile) }
        exportedFile = nil
    }

    // MARK: Import

    public enum FileIssue: String, Equatable, Sendable { case empty, tooLarge, notJSON }

    public nonisolated static func check(_ data: Data) -> FileIssue? {
        if data.isEmpty { return .empty }
        if data.count > maxImportBytes { return .tooLarge }
        if (try? JSONSerialization.jsonObject(with: data)) == nil { return .notJSON }
        return nil
    }

    /// Vérifie un fichier sans rien écrire.
    public func validate(_ data: Data, kind: ImportKind, using reader: CachingReader) async {
        // Même fichier qu'avant (import interrompu, puis revérifié) : même clé, le serveur ne l'importera pas deux fois.
        if data != pendingFile || kind != importKind { importKey = UUID().uuidString }
        importKind = kind
        pendingFile = data
        importState = .validating
        do {
            let result: ImportResult = try await reader.fetchLive(Endpoints.validateImport(file: data))
            importState = .validated(result)
        } catch {
            importState = .failed(error.settingsAPIError)
        }
    }

    public var canConfirmImport: Bool {
        if case .validated(let result) = importState { return result.succeeded && pendingFile != nil }
        return false
    }

    /// Importe le fichier vérifié.
    public func confirmImport(using reader: CachingReader) async {
        guard canConfirmImport, let file = pendingFile else { return }
        importState = .importing
        let request = importKind == .full
            ? Endpoints.importFull(file: file, idempotencyKey: importKey)
            : Endpoints.importJournal(file: file, idempotencyKey: importKey)
        do {
            let result: ImportResult = try await reader.fetchLive(request)
            importState = .imported(result)
            pendingFile = nil
        } catch {
            importState = .failed(error.settingsAPIError)
        }
    }

    public func resetImport() {
        importState = .idle
        pendingFile = nil
    }
}
