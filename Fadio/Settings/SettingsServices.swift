import Foundation
import FadioFeatures

/// Les réglages gardés sur cet iPhone (cycle, vacances, rappels), rangés par compte dans UserDefaults.
final class UserDefaultsDeviceProfileStore: DeviceProfileStoring, @unchecked Sendable {
    private let defaults: UserDefaults
    private let prefix: String

    @MainActor
    init(userID: String? = nil, defaults: UserDefaults = .standard) {
        self.defaults = defaults
        // Une valeur par défaut d'argument est évaluée hors du fil principal : on lit le compte ici.
        let account = userID ?? AppModel.current?.userID
        prefix = account.map { "profile.device.\($0)." } ?? "profile.device."
    }

    func data(for key: String) -> Data? { defaults.data(forKey: prefix + key) }

    func set(_ data: Data?, for key: String) {
        if let data {
            defaults.set(data, forKey: prefix + key)
        } else {
            defaults.removeObject(forKey: prefix + key)
        }
    }
}
