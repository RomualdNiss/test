import SwiftUI
import UIKit
import FadioFeatures

/// Intégrations : Apple Santé (depuis cet iPhone), pont pour raccourcis, services tiers annoncés par le serveur, ChatGPT.
struct IntegrationsView: View {
    /// La seule partie à montrer quand on vient d'une ligne des connexions du profil ; nil : tout l'écran.
    private let focus: IntegrationsSection?
    @Environment(AppModel.self) private var app
    @Environment(\.fadioContext) private var context
    @Environment(\.openURL) private var openURL
    @Environment(\.scenePhase) private var scenePhase
    @State private var model = IntegrationsModel()
    @State private var revoking: ChatGPTConnection?
    @State private var confirmBridgeRevoke = false

    private var health: HealthSyncController { HealthSyncHub.controller }
    private var healthWorkouts: HealthWorkoutsController { HealthWorkoutsHub.controller }

    init(focus: IntegrationsSection? = nil) {
        self.focus = focus
    }

    var body: some View {
        Form {
            if shows(.appleHealth) {
                appleHealthSection
                if healthWorkouts.isAvailable { healthWorkoutsSection }
                bridgeSection
            }
            if let provider = focus?.provider {
                // Un seul service (ligne Garmin ou MyFitnessPal du profil) : sa ligne, même s'il n'est pas annoncé.
                if model.status.value == nil {
                    servicesPendingSection
                } else {
                    thirdPartySection([provider])
                }
            } else if shows(.services) {
                if !model.thirdPartyProviders.isEmpty {
                    thirdPartySection(model.thirdPartyProviders)
                } else if focus == .services {
                    servicesPendingSection
                }
            }
            if shows(.chatGPT) {
                chatGPTSection
            }
            if let error = model.lastError {
                Section {
                    Text(verbatim: error.userMessage).foregroundStyle(Color.fadioCoralText)
                }
                .listRowBackground(Color.fadioSurface)
            }
            if !app.isOnline {
                Section { SettingsOnlineOnlyNote() }
                .listRowBackground(Color.fadioSurface)
            }
        }
        .settingsFormStyle()
        .navigationTitle(Text(titleKey))
        .navigationBarTitleDisplayMode(.inline)
        .task { await model.load(using: context.reader) }
        .refreshable { await model.load(using: context.reader) }
        .onDisappear { model.forgetBridgeToken() }
        // Retour de la page de connexion d'un fournisseur (ouverte dans Safari) : l'état est relu.
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { Task { await model.loadStatus(using: context.reader) } }
        }
        .confirmationDialog(Text("settings.chatgpt.revoke.confirm"), isPresented: Binding(
            get: { revoking != nil }, set: { if !$0 { revoking = nil } }
        ), titleVisibility: .visible, presenting: revoking) { connection in
            Button("settings.chatgpt.revoke", role: .destructive) {
                Task { await model.revoke(connection, using: context.reader) }
            }
            Button("action.cancel", role: .cancel) {}
        } message: { _ in
            Text("settings.chatgpt.revoke.message")
        }
        .confirmationDialog(Text("settings.bridge.revoke.confirm"), isPresented: $confirmBridgeRevoke, titleVisibility: .visible) {
            Button("settings.bridge.revoke", role: .destructive) {
                Task { await model.revokeBridgeToken(using: context.reader) }
            }
            Button("action.cancel", role: .cancel) {}
        }
    }

    private func shows(_ section: IntegrationsSection) -> Bool {
        focus == nil || focus == section
    }

    private var titleKey: LocalizedStringKey {
        switch focus {
        case .none: return "settings.integrations.title"
        case .appleHealth: return "settings.integrations.appleHealth"
        case .services: return "settings.integrations.others"
        case .garmin: return IntegrationProvider.garmin.settingsTitleKey
        case .myFitnessPal: return IntegrationProvider.myFitnessPal.settingsTitleKey
        case .chatGPT: return "settings.chatgpt.title"
        }
    }

    /// Ouvert sur les services tiers avant que l'état du serveur soit lu (ou s'il n'en annonce plus) : jamais un écran vide.
    @ViewBuilder
    private var servicesPendingSection: some View {
        Section {
            if let error = model.status.error, model.status.value == nil {
                Text(verbatim: error.userMessage).foregroundStyle(Color.fadioCoralText)
                Button("action.retry") { Task { await model.loadStatus(using: context.reader) } }
                    .frame(minHeight: 44)
            } else if model.status.value == nil {
                ProgressView().frame(maxWidth: .infinity, minHeight: 44)
            } else {
                Text("settings.integrations.soon.detail").foregroundStyle(.secondary)
            }
        }
        .listRowBackground(Color.fadioSurface)
    }

    // MARK: Apple Santé

    private var appleHealthSection: some View {
        Section {
            if health.isAvailable {
                Toggle(isOn: Binding(
                    get: { health.isEnabled },
                    set: { enabled in
                        Task {
                            if enabled {
                                guard let profile = app.profile else { return }
                                health.configure(userID: profile.id)
                                await health.enable(timeZone: profile.timeZone, using: context.reader)
                                if health.isEnabled { HealthSyncHub.startObserving(app: app) }
                            } else {
                                health.disable()
                                HealthSyncHub.stopObserving()
                            }
                        }
                    }
                )) {
                    Label("settings.health.toggle", systemImage: "heart.fill")
                }
                .disabled(app.profile == nil)
                if health.isEnabled {
                    healthStatus
                    Button("settings.health.syncNow") {
                        Task {
                            guard let profile = app.profile else { return }
                            await health.sync(timeZone: profile.timeZone, using: context.reader, force: true)
                        }
                    }
                    .frame(minHeight: 44)
                    .disabled(health.isSyncing || !app.isOnline)
                }
            } else {
                Label("settings.health.unavailable", systemImage: "heart.slash")
                    .foregroundStyle(.secondary)
            }
        } header: {
            Text("settings.integrations.appleHealth")
        } footer: {
            Text("settings.health.footer")
        }
        .listRowBackground(Color.fadioSurface)
    }

    private var healthWorkoutsSection: some View {
        Section {
            Toggle(isOn: Binding(
                get: { healthWorkouts.isEnabled },
                set: { enabled in
                    guard enabled else { return healthWorkouts.disable() }
                    Task {
                        healthWorkouts.configure(userID: app.userID)
                        await healthWorkouts.enable(today: context.today, using: context.reader)
                    }
                }
            )) {
                Label("settings.healthWorkouts.toggle", systemImage: "dumbbell.fill")
            }
            .disabled(app.userID == nil || app.isDemo)
            .accessibilityIdentifier("settings.healthWorkouts.toggle")
            healthWorkoutsStatus
        } footer: {
            Text("settings.healthWorkouts.footer")
        }
        .listRowBackground(Color.fadioSurface)
    }

    @ViewBuilder
    private var healthWorkoutsStatus: some View {
        switch healthWorkouts.state {
        case .denied:
            Label("settings.healthWorkouts.denied", systemImage: "exclamationmark.triangle")
                .foregroundStyle(Color.fadioCoralText)
        case .failed(let error) where healthWorkouts.isEnabled:
            Label {
                Text(verbatim: error.userMessage)
            } icon: {
                Image(systemName: "exclamationmark.triangle")
            }
            .foregroundStyle(Color.fadioCoralText)
        case .done(let written) where written > 0:
            Label("settings.healthWorkouts.written \(written)", systemImage: "checkmark.circle")
                .foregroundStyle(Color.fadioSuccessText)
        default:
            EmptyView()
        }
    }

    @ViewBuilder
    private var healthStatus: some View {
        switch health.state {
        case .syncing:
            HStack {
                ProgressView()
                Text("settings.health.syncing").foregroundStyle(.secondary)
            }
            .accessibilityElement(children: .combine)
        case .failed(let error):
            Label {
                Text(verbatim: error.kind == .forbidden ? String(localized: "settings.health.denied") : error.userMessage)
            } icon: {
                Image(systemName: "exclamationmark.triangle")
            }
            .foregroundStyle(Color.fadioCoralText)
        case .done(let sentDays) where sentDays > 0:
            Label("settings.health.sent \(sentDays)", systemImage: "checkmark.circle")
                .foregroundStyle(Color.fadioSuccessText)
        default:
            EmptyView()
        }
        // « Dernière synchro » ne date que les synchros réussies ; un échec plus récent est dit à côté.
        if let last = health.lastSyncAt {
            LabeledContent("settings.health.lastSync") {
                Text(last.formatted(.relative(presentation: .named)))
            }
        }
        if let failed = health.lastFailureAt, !health.isSyncing {
            LabeledContent("settings.health.lastFailure") {
                Text(failed.formatted(.relative(presentation: .named)))
            }
            .foregroundStyle(Color.fadioCoralText)
        }
    }

    // MARK: Pont (raccourci, app tierce)

    private var bridgeSection: some View {
        Section {
            if let token = model.revealedBridgeToken {
                VStack(alignment: .leading, spacing: 8) {
                    Text("settings.bridge.once").font(.subheadline.weight(.semibold))
                    Text(verbatim: token)
                        .font(.body.monospaced())
                        .textSelection(.enabled)
                    if let url = model.revealedWebhookURL {
                        Text(verbatim: url.absoluteString)
                            .font(.footnote.monospaced())
                            .foregroundStyle(.secondary)
                            .textSelection(.enabled)
                    }
                    Button {
                        UIPasteboard.general.setItems([[UIPasteboard.typeAutomatic: token]],
                                                      options: [.localOnly: true, .expirationDate: Date().addingTimeInterval(120)])
                    } label: {
                        Label("settings.bridge.copy", systemImage: "doc.on.doc")
                    }
                    .frame(minHeight: 44)
                }
            } else if let bridge = model.appleHealthBridge, bridge.active {
                LabeledContent("settings.bridge.active") {
                    if let hint = bridge.tokenHint { Text(verbatim: "…\(hint)") }
                }
                Button("settings.bridge.revoke", role: .destructive) { confirmBridgeRevoke = true }
                    .frame(minHeight: 44)
                    .disabled(!app.isOnline || model.busy == "bridge")
            } else {
                Button("settings.bridge.create") { Task { await model.createBridgeToken(using: context.reader) } }
                    .frame(minHeight: 44)
                    .disabled(!app.isOnline || model.busy == "bridge")
            }
        } header: {
            Text("settings.bridge.title")
        } footer: {
            Text("settings.bridge.footer")
        }
        .listRowBackground(Color.fadioSurface)
    }

    // MARK: Services tiers

    private func thirdPartySection(_ providers: [IntegrationProvider]) -> some View {
        Section("settings.integrations.others") {
            ForEach(providers, id: \.self) { provider in
                let state = model.state(for: provider)
                // Non annoncé par le serveur, ou sans ses accès : « Bientôt disponible ».
                if model.availability(of: provider) == .soon {
                    // Le serveur n'a pas encore les accès de ce service : pas de faux bouton.
                    VStack(alignment: .leading, spacing: 4) {
                        LabeledContent {
                            Text("settings.integrations.soon")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(Color.fadioVioletText)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 4)
                                .background(Color.fadioViolet.opacity(0.12), in: Capsule())
                        } label: {
                            Text(provider.settingsTitleKey)
                        }
                        Text("settings.integrations.soon.detail")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                    .frame(minHeight: 44)
                    .accessibilityElement(children: .combine)
                } else {
                VStack(alignment: .leading, spacing: 8) {
                    LabeledContent {
                        Text(state?.connected == true ? LocalizedStringKey("settings.integrations.connected") : "settings.integrations.notConnected")
                    } label: {
                        Text(provider.settingsTitleKey)
                    }
                    if let error = model.providerErrors[provider] {
                        Text(verbatim: error.userMessage).font(.footnote).foregroundStyle(Color.fadioCoralText)
                    } else if let error = state?.error, !error.isEmpty {
                        Text(verbatim: error).font(.footnote).foregroundStyle(Color.fadioCoralText)
                    }
                    HStack {
                        if state?.connected == true {
                            Button("settings.integrations.sync") { Task { await model.sync(provider, using: context.reader) } }
                                .buttonStyle(.bordered)
                            Button("settings.integrations.disconnect", role: .destructive) {
                                Task { await model.disconnect(provider, using: context.reader) }
                            }
                            .buttonStyle(.bordered)
                        } else {
                            Button("settings.integrations.connect") {
                                Task {
                                    if let url = await model.connect(provider, using: context.reader) { openURL(url) }
                                }
                            }
                            .buttonStyle(.bordered)
                        }
                    }
                    .frame(minHeight: 44)
                    .disabled(!app.isOnline || model.busy == provider.rawValue)
                }
                .padding(.vertical, 4)
                }
            }
        }
        .listRowBackground(Color.fadioSurface)
    }

    // MARK: ChatGPT

    private var chatGPTSection: some View {
        Section {
            switch model.connections {
            case .idle, .loading(nil):
                ProgressView()
            case .failed(let error, nil):
                VStack(alignment: .leading, spacing: 8) {
                    Text(verbatim: error.userMessage)
                    Button("action.retry") { Task { await model.loadConnections(using: context.reader) } }
                        .frame(minHeight: 44)
                }
            default:
                let connections = model.connections.value ?? []
                if connections.isEmpty {
                    Text("settings.chatgpt.empty").foregroundStyle(.secondary)
                } else {
                    ForEach(connections) { connection in
                        ChatGPTConnectionRow(connection: connection,
                                             isBusy: model.busy == connection.id || !app.isOnline,
                                             removeWrite: { Task { await model.removeWriteAccess(connection, using: context.reader) } },
                                             revoke: { revoking = connection })
                    }
                }
            }
        } header: {
            Text("settings.chatgpt.title")
        } footer: {
            Text("settings.chatgpt.footer")
        }
        .listRowBackground(Color.fadioSurface)
    }
}

private struct ChatGPTConnectionRow: View {
    let connection: ChatGPTConnection
    let isBusy: Bool
    let removeWrite: () -> Void
    let revoke: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(verbatim: connection.clientName ?? "ChatGPT").font(.headline)
            Text(connection.canWrite == true ? LocalizedStringKey("settings.chatgpt.canWrite") : "settings.chatgpt.readOnly")
                .font(.subheadline)
                .foregroundStyle(.secondary)
            HStack {
                if connection.canWrite == true {
                    Button("settings.chatgpt.removeWrite", action: removeWrite)
                        .buttonStyle(.bordered)
                }
                Button("settings.chatgpt.revoke", role: .destructive, action: revoke)
                    .buttonStyle(.bordered)
            }
            .frame(minHeight: 44)
            .disabled(isBusy)
        }
        .padding(.vertical, 4)
    }
}
