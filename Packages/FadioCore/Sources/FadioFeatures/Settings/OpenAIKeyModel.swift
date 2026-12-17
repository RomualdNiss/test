import Foundation
import Observation

/// La clé OpenAI du compte (analyse des repas en photo ou en texte, bilans rédigés).
/// La clé n'est jamais gardée ni réaffichée : après lecture ou enregistrement, seul « une clé est enregistrée » reste.
/// Les données privées ne passent jamais par le cache disque (`fetchLive`).
@MainActor
@Observable
public final class OpenAIKeyModel {
    public enum Status: Equatable, Sendable {
        case unknown
        case loading
        case none
        case saved
        /// Lecture impossible (hors ligne…) : on ne sait pas.
        case failed(APIError)
    }

    public enum Issue: String, Equatable, Sendable {
        case empty
        case containsSpaces
        case tooShort
    }

    public private(set) var status: Status = .unknown
    /// Ce que l'utilisateur tape. Vidé dès l'enregistrement.
    public var input = ""
    public private(set) var isWorking = false
    public private(set) var errors = ServerFormErrors()

    public init() {}

    /// Lit seulement la présence d'une clé ; la valeur est jetée aussitôt.
    public func load(using reader: CachingReader) async {
        status = .loading
        do {
            let data: PrivateData = try await reader.fetchLive(Endpoints.privateData())
            status = data.hasOpenAIKey ? .saved : .none
        } catch {
            status = .failed(error.settingsAPIError)
        }
    }

    public var trimmedInput: String { input.trimmingCharacters(in: .whitespacesAndNewlines) }

    public var issue: Issue? {
        let key = trimmedInput
        if key.isEmpty { return .empty }
        if key.contains(where: \.isWhitespace) { return .containsSpaces }
        if key.count < 20 { return .tooShort }
        return nil
    }

    /// Une clé OpenAI commence normalement par `sk-` ; sinon on prévient sans bloquer.
    public var looksUnusual: Bool { issue == nil && !trimmedInput.hasPrefix("sk-") }

    public var canSave: Bool { issue == nil && !isWorking }

    /// Enregistre la clé tapée, puis l'oublie.
    @discardableResult
    public func save(using reader: CachingReader) async -> Bool {
        guard canSave else { return false }
        let key = trimmedInput
        return await send(PrivateDataPatch(openaiApiKey: key), using: reader, onSuccess: .saved)
    }

    /// Retire la clé du compte (chaîne vide).
    @discardableResult
    public func remove(using reader: CachingReader) async -> Bool {
        await send(PrivateDataPatch(openaiApiKey: ""), using: reader, onSuccess: .none)
    }

    private func send(_ patch: PrivateDataPatch, using reader: CachingReader, onSuccess: Status) async -> Bool {
        isWorking = true
        errors = ServerFormErrors()
        defer { isWorking = false }
        do {
            _ = try await reader.sendLive(Endpoints.updatePrivateData(patch))
            input = ""
            status = onSuccess
            return true
        } catch {
            errors = ServerFormErrors(error.settingsAPIError)
            return false
        }
    }

    /// À appeler quand l'écran disparaît : rien de tapé ne reste en mémoire.
    public func forgetInput() { input = "" }
}
