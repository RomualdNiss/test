import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
@testable import FadioCore

/// Un transport qui rend des réponses écrites d'avance et garde les requêtes reçues.
final class ScriptedTransport: HTTPTransport, @unchecked Sendable {
    enum Step {
        case respond(HTTPResponse)
        case fail(Error)
    }

    private let lock = NSLock()
    private var steps: [Step]
    private(set) var requests: [URLRequest] = []

    init(_ steps: [Step]) {
        self.steps = steps
    }

    func send(_ request: URLRequest) async throws -> HTTPResponse {
        let step: Step = lock.withLock {
            requests.append(request)
            precondition(!steps.isEmpty, "Requête inattendue : \(request.url?.absoluteString ?? "?")")
            return steps.removeFirst()
        }
        switch step {
        case .respond(let response): return response
        case .fail(let error): throw error
        }
    }

    var sentRequests: [URLRequest] { lock.withLock { requests } }
}

final class StubTokens: AccessTokenProvider, @unchecked Sendable {
    private let lock = NSLock()
    private var current: String?
    private let refreshed: String?
    private(set) var refreshCount = 0

    init(current: String?, refreshed: String? = nil) {
        self.current = current
        self.refreshed = refreshed
    }

    func accessToken() async -> String? { lock.withLock { current } }

    func refreshedAccessToken() async -> String? {
        lock.withLock {
            refreshCount += 1
            current = refreshed
            return refreshed
        }
    }

    var refreshes: Int { lock.withLock { refreshCount } }
}

func json(_ status: Int, _ body: String, headers: [String: String] = [:]) -> HTTPResponse {
    HTTPResponse(status: status, headers: headers, body: Data(body.utf8))
}

let testBaseURL = URL(string: "https://api.example.test/api/v2")!
