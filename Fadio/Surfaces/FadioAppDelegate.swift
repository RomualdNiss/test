import UIKit
import UserNotifications

/// Délégué d'app pour les surfaces iOS : actions rapides (lancement à froid et à chaud), lien de lancement,
/// et branchement des intents dès le démarrage (même lancé en arrière-plan par un widget ou Siri).
///
/// Intégration (une ligne, dans `FadioApp`) :
/// `@UIApplicationDelegateAdaptor(FadioAppDelegate.self) private var appDelegate`
final class FadioAppDelegate: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        SurfaceIntentHandlers.install()
        // Avant la fin du lancement : iOS peut lancer l'app en arrière-plan pour un bouton de notification.
        UNUserNotificationCenter.current().delegate = NotificationResponder.shared
        MainActor.assumeIsolated { RestNotifier.registerCategory() }
        // Santé peut lancer l'app en arrière-plan pour livrer des pas ou une pesée : l'observation doit
        // repartir dès le lancement, avant tout écran.
        MainActor.assumeIsolated { HealthSyncHub.resumeObservingIfNeeded() }
        return true
    }

    func application(_ application: UIApplication, didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data) {
        MainActor.assumeIsolated { RemotePushCenter.shared.didRegister(token: deviceToken) }
    }

    func application(_ application: UIApplication, configurationForConnecting connectingSceneSession: UISceneSession,
                     options: UIScene.ConnectionOptions) -> UISceneConfiguration {
        if let item = options.shortcutItem {
            SurfaceInbox.shared.receive(shortcutType: item.type)
        }
        if let url = options.urlContexts.first?.url {
            SurfaceInbox.shared.receive(url: url)
        }
        let configuration = UISceneConfiguration(name: nil, sessionRole: connectingSceneSession.role)
        configuration.delegateClass = FadioSceneDelegate.self
        return configuration
    }
}

/// Reçoit les actions rapides quand l'app tourne déjà. SwiftUI garde la gestion de la fenêtre.
final class FadioSceneDelegate: NSObject, UIWindowSceneDelegate {
    func windowScene(_ windowScene: UIWindowScene, performActionFor shortcutItem: UIApplicationShortcutItem,
                     completionHandler: @escaping (Bool) -> Void) {
        completionHandler(SurfaceInbox.shared.receive(shortcutType: shortcutItem.type))
    }
}
