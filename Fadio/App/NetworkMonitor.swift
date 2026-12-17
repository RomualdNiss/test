import Foundation
import Network

/// Prévient quand le réseau revient, pour vider la file d'écritures.
final class NetworkMonitor: @unchecked Sendable {
    private let monitor = NWPathMonitor()
    private let queue = DispatchQueue(label: "Fadio.NetworkMonitor")

    func start(onChange: @escaping @Sendable (Bool) -> Void) {
        monitor.pathUpdateHandler = { path in onChange(path.status == .satisfied) }
        monitor.start(queue: queue)
    }

    deinit {
        monitor.cancel()
    }
}
