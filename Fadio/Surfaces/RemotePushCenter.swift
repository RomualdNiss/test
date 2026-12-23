import UIKit
import UserNotifications
import FadioFeatures

/// Les notifications envoyées par le serveur : réactions, commentaires, demandes d'amis, bilan de la semaine.
///
/// Éteint tant que `FadioRemotePush` vaut `false` dans Info.plist : il faut d'abord activer « Push Notifications »
/// sur l'identifiant de l'app chez Apple et donner sa clé au serveur (voir docs/notifications.md).
@MainActor
final class RemotePushCenter {
    static let shared = RemotePushCenter()

    static let isAvailable = Bundle.main.object(forInfoDictionaryKey: "FadioRemotePush") as? Bool ?? false

    /// Le serveur a inscrit cet iPhone et sait envoyer : le bilan de la semaine viendra de lui.
    private(set) var isActive = false
    private var token: String?
    /// La dernière inscription réussie, pour ne pas la renvoyer à chaque retour dans l'app.
    private var registered: (device: PushDevice, account: String)?

    /// À l'ouverture et après un changement de réglage. Ne pose jamais la question d'iOS.
    func refresh(model: AppModel) {
        guard Self.isAvailable, !model.isDemo, model.phase == .ready else { return }
        Task {
            let status = await UNUserNotificationCenter.current().notificationSettings().authorizationStatus
            guard status == .authorized || status == .provisional else { return }
            // Le jeton peut changer : Apple demande de le redemander à chaque lancement.
            if token == nil {
                UIApplication.shared.registerForRemoteNotifications()
            } else {
                await send(model: model)
            }
        }
    }

    func didRegister(token data: Data) {
        token = data.map { String(format: "%02x", $0) }.joined()
        guard let model = AppModel.current else { return }
        Task { await send(model: model) }
    }

    /// Avant la déconnexion, tant que le compte peut encore parler au serveur.
    func unregister(model: AppModel) async {
        defer {
            registered = nil
            isActive = false
        }
        guard Self.isAvailable, registered != nil, let token, let request = try? Endpoints.unregisterPush(token: token) else { return }
        _ = try? await model.api.send(request)
    }

    private func send(model: AppModel) async {
        guard let token, let account = model.userID, model.phase == .ready else { return }
        let settings = DeviceProfileModel(store: UserDefaultsDeviceProfileStore(userID: account)).reminders
        let kinds = PushDevice.Kinds(friends: settings.isOn(.friends), reports: settings.isOn(.reports))
        #if DEBUG
        let isSandbox = true
        #else
        let isSandbox = false
        #endif
        let device = PushDevice(token: token, isSandbox: isSandbox, bundleId: Bundle.main.bundleIdentifier ?? "",
                                locale: Bundle.main.preferredLocalizations.first ?? "fr", kinds: kinds)
        if let registered, registered.device == device, registered.account == account { return }
        guard let request = try? Endpoints.registerPush(device),
              let answer: PushRegistration = try? await model.api.send(request) else { return }
        guard model.userID == account else { return }
        registered = (device, account)
        isActive = answer.configured
        ReminderCenter.shared.schedule(model: model)
    }
}
