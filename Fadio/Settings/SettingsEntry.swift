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
        case .reminders:
            SettingsStack { DeviceSettingsRoot { RemindersView(model: $0) } }
        case .cycle:
            SettingsStack { DeviceSettingsRoot { CycleView(model: $0) } }
        case .vacation:
            SettingsStack { DeviceSettingsRoot { VacationView(model: $0) } }
        case .imports:
            SettingsStack { HistoryImportView() }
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
            .onChange(of: scenePhase) { _, phase in
                if phase == .active { Task { await syncHealthIfNeeded() } }
            }
            .onChange(of: app.isOnline) { _, online in
                if online { Task { await syncHealthIfNeeded() } }
            }
    }

    private func syncHealthIfNeeded() async {
        let controller = HealthSyncHub.controller
        controller.configure(userID: app.profile?.id)
        guard app.isOnline, let context = app.context, let profile = app.profile else { return }
        await controller.syncIfNeeded(timeZone: profile.timeZone, using: context.reader)
        await HealthSyncHub.afterSync(controller, app: app)
    }
}
