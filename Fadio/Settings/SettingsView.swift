import SwiftUI
import FadioFeatures

/// L'écran Réglages : compte, objectif, préférences, connexions, synchronisation, données.
struct SettingsView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.fadioContext) private var context
    @Environment(\.dismiss) private var dismiss
    @State private var preferences: PreferencesModel?
    @State private var showsSync = false

    var body: some View {
        NavigationStack {
            Form {
                accountSection
                Section("settings.section.goal") {
                    NavigationLink { GoalPlanView() } label: {
                        Label("settings.goalPlan.title", systemImage: "target")
                    }
                }
                if let preferences {
                    PreferencesSection(model: preferences)
                }
                Section {
                    NavigationLink { IntegrationsView() } label: {
                        Label("settings.integrations.title", systemImage: "heart.text.square")
                    }
                    NavigationLink { OpenAIKeyView() } label: {
                        Label("settings.openai.title", systemImage: "sparkles")
                    }
                } header: {
                    Text("settings.section.connections")
                }
                syncSection
                Section {
                    NavigationLink { DataView() } label: {
                        Label("settings.data.title", systemImage: "externaldrive")
                    }
                }
                Section {
                    Button("settings.signOut") {
                        Task {
                            await app.signOut()
                            dismiss()
                        }
                    }
                    .frame(minHeight: 44)
                }
                DeleteAccountSection()
            }
            .navigationTitle(Text("settings.title"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("action.done") { dismiss() }
                }
            }
            .sheet(isPresented: $showsSync) {
                SyncDetailView().environment(app)
            }
            .task {
                if preferences == nil { preferences = PreferencesModel(profile: app.profile) }
                await preferences?.load(using: context.reader)
            }
            .onChange(of: app.profile) { _, profile in preferences?.profileChanged(profile) }
        }
    }

    private var accountSection: some View {
        Section("settings.account") {
            NavigationLink { ProfileEditView() } label: {
                HStack(spacing: 12) {
                    Image(systemName: "person.crop.circle.fill")
                        .font(.largeTitle)
                        .foregroundStyle(Color.accentColor)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        if let name = app.profile?.displayName ?? app.profile?.username, !name.isEmpty {
                            Text(verbatim: name).font(.headline)
                        } else {
                            Text("settings.account.noName").font(.headline)
                        }
                        Text("settings.profile.edit")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(.vertical, 4)
                .accessibilityElement(children: .combine)
            }
        }
    }

    private var syncSection: some View {
        Section {
            LabeledContent("settings.sync.pending") { Text(app.pendingCount, format: .number) }
            if app.failedCount > 0 {
                Button {
                    showsSync = true
                } label: {
                    LabeledContent("settings.sync.failed") {
                        Text(app.failedCount, format: .number).foregroundStyle(Color("Coral"))
                    }
                }
                .frame(minHeight: 44)
                .accessibilityHint(Text("sync.banner.hint"))
            }
            Button("settings.sync.now") { Task { await app.flush() } }
                .frame(minHeight: 44)
                .disabled(!app.isOnline || app.pendingCount == 0)
        } header: {
            Text("settings.sync")
        } footer: {
            Text("settings.sync.footer")
        }
    }
}

/// Unités, format de date, objectif d'eau : des gestes, enregistrés même hors ligne.
private struct PreferencesSection: View {
    @Environment(\.fadioContext) private var context
    let model: PreferencesModel

    var body: some View {
        Section {
            Picker("settings.units", selection: Binding(
                get: { model.units },
                set: { value in Task { await model.setUnits(value, writer: context.writer) } }
            )) {
                ForEach(MeasurementUnits.allCases, id: \.self) { units in
                    Text(units.settingsTitleKey).tag(units)
                }
            }
            Picker("settings.dateFormat", selection: Binding(
                get: { model.dateFormat },
                set: { value in if let value { Task { await model.setDateFormat(value, writer: context.writer) } } }
            )) {
                if model.dateFormat == nil {
                    Text("settings.dateFormat.auto").tag(DateFormatPreference?.none)
                }
                ForEach(DateFormatPreference.allCases, id: \.self) { format in
                    Text(format.settingsTitleKey).tag(DateFormatPreference?.some(format))
                }
            }
            hydrationRow
            if let error = model.lastError {
                Text(verbatim: error.userMessage)
                    .font(.footnote)
                    .foregroundStyle(Color("Coral"))
            }
        } header: {
            Text("settings.section.preferences")
        } footer: {
            Text("settings.preferences.footer")
        }
    }

    @ViewBuilder
    private var hydrationRow: some View {
        if let liters = model.hydrationLiters {
            Stepper(value: Binding(
                get: { liters },
                set: { value in Task { await model.setHydration(value, writer: context.writer) } }
            ), in: PreferencesModel.hydrationRange, step: PreferencesModel.hydrationStep) {
                LabeledContent("settings.hydration") { Text(verbatim: Format.liters(liters)) }
            }
            .accessibilityValue(Text(verbatim: Format.liters(liters)))
        } else if model.hydration.isLoading {
            LabeledContent("settings.hydration") { ProgressView() }
        } else {
            LabeledContent("settings.hydration") {
                Button("action.retry") { Task { await model.load(using: context.reader) } }
            }
        }
    }
}

/// Supprimer le compte : il faut taper le mot demandé pour confirmer.
struct DeleteAccountSection: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var confirming = false
    @State private var typed = ""
    @State private var isDeleting = false
    @State private var deleteError: String?

    private var confirmationWord: String { String(localized: "settings.delete.confirm.word") }

    private var typedMatches: Bool {
        typed.trimmingCharacters(in: .whitespacesAndNewlines).localizedUppercase == confirmationWord.localizedUppercase
    }

    var body: some View {
        Section {
            Button(role: .destructive) {
                typed = ""
                confirming = true
            } label: {
                if isDeleting {
                    ProgressView()
                } else {
                    Text("settings.delete")
                }
            }
            .frame(minHeight: 44)
            .disabled(isDeleting || !app.isOnline)
        } footer: {
            if let deleteError {
                Text(verbatim: deleteError).foregroundStyle(Color("Coral"))
            } else if !app.isOnline {
                Text("settings.delete.offline")
            } else {
                Text("settings.delete.footer")
            }
        }
        .alert(Text("settings.delete.confirm.title"), isPresented: $confirming) {
            TextField("settings.delete.confirm.placeholder", text: $typed)
                .textInputAutocapitalization(.characters)
                .autocorrectionDisabled()
            Button("settings.delete.confirm.action", role: .destructive) {
                guard typedMatches else {
                    deleteError = String(localized: "settings.delete.confirm.mismatch")
                    return
                }
                Task { await deleteAccount() }
            }
            // Pas de `.disabled` ici : les boutons d'une alerte ne se réactivent pas pendant la saisie.
            Button("action.cancel", role: .cancel) {}
        } message: {
            Text("settings.delete.confirm.message \(confirmationWord)")
        }
    }

    private func deleteAccount() async {
        isDeleting = true
        deleteError = nil
        defer { isDeleting = false }
        let userID = app.profile?.id
        do {
            try await app.deleteAccount()
            // Ce que la synchro Santé gardait pour ce compte part aussi.
            if let userID { UserDefaultsHealthMemoryStore().remove(userID: userID) }
            HealthSyncHub.controller.configure(userID: nil)
            dismiss()
        } catch {
            deleteError = error.userMessage
        }
    }
}
