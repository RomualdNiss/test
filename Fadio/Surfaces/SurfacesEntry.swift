import SwiftUI
import UIKit
import FadioFeatures

// Point d'entrée des surfaces iOS (agent « Surfaces ») : liens profonds, actions rapides, Live Activity,
// instantané des widgets. Contrat avec la coquille : ne pas renommer.

/// Posé une fois à la racine connectée (l'app est `ready`) :
/// - applique les destinations en attente (liens `fadiotest://`, actions rapides, intents) ;
/// - tient à jour les actions rapides de l'icône ;
/// - montre la visite guidée après l'onboarding (une fois sur cet iPhone) ;
/// - réécrit l'instantané des widgets après chaque synchronisation et au retour au premier plan.
struct SurfacesDomain: ViewModifier {
    @Environment(AppModel.self) private var app
    @Environment(\.scenePhase) private var scenePhase
    @State private var inbox = SurfaceInbox.shared
    @State private var tour = GuidedTourCenter.tour
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .overlay {
                // Visite guidée courte, une seule fois après l'onboarding (jamais en mode démo).
                if let step = tour.step {
                    GuidedTourOverlay(tour: tour, step: step)
                        .fontDesign(.rounded)
                }
            }
            .task {
                guard !app.isDemo, tour.isPending else { return }
                // Laisse l'accueil se dessiner avant de le commenter.
                try? await Task.sleep(for: .milliseconds(900))
                guard !Task.isCancelled else { return }
                withAnimation(reduceMotion ? nil : FadioMotion.smooth) {
                    _ = tour.startIfPending()
                }
            }
            .onOpenURL { url in inbox.receive(url: url) }
            .onAppear {
                // Au cas où le délégué d'app n'est pas branché : les intents restent utilisables.
                SurfaceIntentHandlers.install()
                updateQuickActions()
            }
            .onChange(of: inbox.pending, initial: true) { _, pending in
                // Hors d'une tâche liée à `pending` : l'effacer ne doit pas annuler l'ouverture en cours.
                guard pending != nil, let request = inbox.take() else { return }
                Task { await open(request.link, fromURL: request.fromURL) }
            }
            .task(id: app.syncGeneration) {
                SurfaceActions.sendPendingWater()
                SurfaceActions.sendPendingFoods()
                await SurfaceActions.refreshSnapshot(model: app)
                await SurfaceActions.refreshNextWorkout(model: app)
                await SurfaceActions.refreshTrends(model: app)
            }
            .onChange(of: scenePhase) { _, phase in
                switch phase {
                case .active:
                    SurfaceActions.sendPendingWater()
                    SurfaceActions.sendPendingFoods()
                    FastingCenter.shared.refresh()
                    WorkoutCenter.shared.refreshActivity()
                    Task {
                        await SurfaceActions.refreshSnapshot(model: app)
                        await SurfaceActions.refreshNextWorkout(model: app)
                        await SurfaceActions.refreshTrends(model: app)
                    }
                case .background:
                    updateQuickActions()
                default:
                    break
                }
            }
            .onChange(of: app.router.liveWorkout) { _, _ in
                updateQuickActions()
                Task {
                    await SurfaceActions.refreshSnapshot(model: app)
                    await SurfaceActions.refreshNextWorkout(model: app, force: true)
                    await SurfaceActions.refreshTrends(model: app, force: true)
                }
            }
            .onDisappear {
                // La coquille disparaît à la déconnexion : plus rien du compte sur l'écran d'accueil.
                if app.phase != .ready {
                    UIApplication.shared.shortcutItems = []
                    SurfaceActions.clearSnapshot()
                }
            }
    }

    /// Applique une destination au routeur ; la séance se résout avec l'API (reprendre, prévue, libre).
    @MainActor
    private func open(_ link: DeepLink, fromURL: Bool) async {
        let router = app.router
        let today = app.context?.today ?? DayKey(date: .now, timeZone: app.profile?.timeZone ?? .current)
        let command = link.command(today: today, fromURL: fromURL)
        if router.apply(command) { return }

        if router.liveWorkout != nil {
            router.dismissFullScreen()
            router.expandWorkout()
            return
        }
        // Une séance gardée sur cet iPhone (app relancée, même hors ligne) : c'est elle qu'on reprend.
        if let kept = WorkoutCenter.shared.engine?.state {
            WorkoutCenter.shared.pendingResume = nil
            router.dismissFullScreen()
            router.startWorkout(.resume(sessionId: kept.sessionId))
            return
        }
        guard let context = app.context else {
            router.apply(.show(.today))
            return
        }
        switch await WorkoutLauncher.choose(context: context, resumeOnly: command != .startWorkout) {
        case .start(let start):
            router.dismissFullScreen()
            router.startWorkout(start)
        case .nothingToResume:
            router.apply(command == .resumeOrPrograms ? SurfaceCommand.programsFallback : .show(.today))
        }
    }

    /// Les actions rapides de l'icône, dans la langue de l'utilisateur.
    @MainActor
    private func updateQuickActions() {
        let live = app.router.liveWorkout != nil
        UIApplication.shared.shortcutItems = QuickAction.ordered(hasLiveWorkout: live).map { action in
            UIApplicationShortcutItem(
                type: action.type,
                localizedTitle: String(localized: String.LocalizationValue(action.titleKey(hasLiveWorkout: live))),
                localizedSubtitle: String(localized: String.LocalizationValue(action.subtitleKey(hasLiveWorkout: live))),
                icon: UIApplicationShortcutIcon(systemImageName: action.symbolName),
                userInfo: nil
            )
        }
    }
}
