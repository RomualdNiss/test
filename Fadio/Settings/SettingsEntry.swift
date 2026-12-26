import SwiftUI
import FadioFeatures

// Points d'entrée du domaine Réglages et Santé (agent « Settings »). Contrat avec la coquille : ne pas renommer.

struct SettingsSheetView: View {
    let route: SettingsSheet

    var body: some View {
        switch route {
        case .settings:
            SettingsView()
        case .goalPlan:
            SettingsStack { GoalPlanView() }
        case .profile:
            SettingsStack { ProfileEditView() }
        case .openAIKey:
            SettingsStack { OpenAIKeyView() }
        case .integrations:
            SettingsStack { IntegrationsView() }
        case .data:
            SettingsStack { DataView() }
        case .notifications:
            SettingsStack { DeviceSettingsRoot { NotificationSettingsView(model: $0) } }
        case .reminders:
            SettingsStack { DeviceSettingsRoot { RemindersView(model: $0) } }
        case .cycle:
            SettingsStack { DeviceSettingsRoot { CycleView(model: $0) } }
        case .vacation:
            SettingsStack { DeviceSettingsRoot { VacationView(model: $0) } }
        case .imports:
            SettingsStack { HistoryImportView() }
        case .importsFrom(let source):
            SettingsStack { HistoryImportView(initialSource: source) }
        case .integrationsSection(let section):
            SettingsStack { IntegrationsView(focus: section) }
        }
    }
}

/// Un écran de réglages ouvert seul (depuis un autre domaine) : sa pile et un bouton « OK ».
struct SettingsStack<Content: View>: View {
    @Environment(\.dismiss) private var dismiss
    @ViewBuilder let content: () -> Content

    var body: some View {
        NavigationStack {
            content()
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("action.done") { dismiss() }
                    }
                }
        }
    }
}

/// Ouvre un réglage de cet iPhone seul (depuis le profil) : le modèle est lu pour le compte connecté.
struct DeviceSettingsRoot<Content: View>: View {
    @Environment(AppModel.self) private var app
    @State private var model: DeviceProfileModel?
    @ViewBuilder let content: (DeviceProfileModel) -> Content

    var body: some View {
        Group {
            if let model {
                content(model)
            } else {
                LoadingStateView()
            }
        }
        .onAppear {
            if model == nil { model = DeviceProfileModel(store: UserDefaultsDeviceProfileStore(userID: app.userID)) }
        }
    }
}

/// Posé à la racine connectée : synchronisation Apple Santé au lancement, au retour dans l'app et au retour du réseau.
struct SettingsDomain: ViewModifier {
    @Environment(AppModel.self) private var app
    @Environment(\.scenePhase) private var scenePhase

    func body(content: Content) -> some View {
        content
            .environment(HealthSyncHub.controller)
            .task(id: app.profile?.id) { await syncHealthIfNeeded() }
            // Les rappels suivent la journée : un repas noté, une pesée ou une séance finie les retire.
            .task(id: app.syncGeneration) { ReminderCenter.shared.schedule(model: app) }
            // Une séance finie, corrigée ou supprimée est arrivée au serveur : Santé suit. Quelques secondes
            // d'attente regroupent les écritures rapprochées.
            .task(id: app.syncGeneration) {
                try? await Task.sleep(for: .seconds(5))
                guard !Task.isCancelled else { return }
                syncHealthWorkouts()
            }
            .onChange(of: app.router.liveWorkout) { _, _ in ReminderCenter.shared.schedule(model: app) }
            .onChange(of: scenePhase) { _, phase in
                guard phase == .active else { return }
                Task { await syncHealthIfNeeded() }
                syncHealthWorkouts()
                ReminderCenter.shared.schedule(model: app)
                RemotePushCenter.shared.refresh(model: app)
            }
            .onAppear { RemotePushCenter.shared.refresh(model: app) }
            .onChange(of: app.isOnline) { _, online in
                guard online else { return }
                Task { await syncHealthIfNeeded() }
                syncHealthWorkouts()
                // Un réglage changé hors ligne n'a pas encore atteint le serveur.
                RemotePushCenter.shared.refresh(model: app)
            }
            // Des journées sont parties : les écrans relisent le serveur (pas, poids à jour), sans attendre
            // un vidage de la file d'écritures.
            .onChange(of: HealthSyncHub.controller.deliveries) { _, _ in
                app.remoteDataChanged()
            }
    }

    private func syncHealthIfNeeded() async {
        await HealthSyncHub.syncIfNeeded(app: app)
    }

    /// Dans sa propre tâche : un changement d'écran ne doit pas couper une écriture dans Santé.
    private func syncHealthWorkouts() {
        Task { await HealthWorkoutsHub.syncIfNeeded(app: app) }
    }
}
