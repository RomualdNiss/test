import SwiftUI
import FadioFeatures

/// L'écran Réglages : compte, objectif, préférences, connexions, synchronisation, données.
struct SettingsView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.fadioContext) private var context
    @Environment(\.dismiss) private var dismiss
    @State private var preferences: PreferencesModel?
    @State private var showsSync = false
    @State private var device: DeviceProfileModel?

    var body: some View {
        NavigationStack {
            Form {
                accountSection
                Section("settings.section.goal") {
                    NavigationLink { GoalPlanView() } label: {
                        SettingsRowLabel("settings.goalPlan.title", symbol: "target", color: .fadioViolet)
                    }
                }
                .listRowBackground(Color.fadioSurface)
                if let preferences {
                    PreferencesSection(model: preferences)
                }
                AppearanceSection()
                Section {
                    NavigationLink { IntegrationsView() } label: {
                        SettingsRowLabel("settings.integrations.title", symbol: "heart.text.square", color: .fadioCoral)
                    }
                    NavigationLink { OpenAIKeyView() } label: {
                        SettingsRowLabel("settings.openai.title", symbol: "sparkles", color: .fadioViolet)
                    }
                } header: {
                    Text("settings.section.connections")
                }
                .listRowBackground(Color.fadioSurface)
                if let device {
                    notificationsSection(device)
                    deviceSection(device)
                }
                syncSection
                Section {
                    NavigationLink { DataView() } label: {
                        SettingsRowLabel("settings.data.title", symbol: "externaldrive", color: .fadioSky)
                    }
                    NavigationLink { HistoryImportView() } label: {
                        SettingsRowLabel("settings.imports.title", symbol: "square.and.arrow.down", color: .fadioSky)
                    }
                }
                .listRowBackground(Color.fadioSurface)
                Section {
                    // Ferme les réglages puis relance la visite par-dessus l'app.
                    Button {
                        dismiss()
                        GuidedTourCenter.tour.replay()
                    } label: {
                        SettingsRowLabel("settings.tour.replay", symbol: "sparkles", color: .fadioViolet)
                    }
                    .frame(minHeight: 44)
                    .foregroundStyle(Color.fadioInk)
                }
                .listRowBackground(Color.fadioSurface)
                Section {
                    Button("settings.signOut") {
                        Task {
                            await app.signOut()
                            dismiss()
                        }
                    }
                    .frame(minHeight: 44)
                    .foregroundStyle(Color.fadioVioletText)
                }
                .listRowBackground(Color.fadioSurface)
                Section {
                    NavigationLink {
                        CreditsView()
                    } label: {
                        SettingsRowLabel("settings.credits", symbol: "text.book.closed", color: .fadioViolet)
                    }
                    .frame(minHeight: 44)
                }
                .listRowBackground(Color.fadioSurface)
                DeleteAccountSection()
            }
            .settingsFormStyle()
            .navigationTitle(Text("settings.title"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("action.done") { dismiss() }
                }
            }
            .sheet(isPresented: $showsSync) {
                SyncDetailView().environment(app)
            }
            .task {
                if device == nil { device = DeviceProfileModel(store: UserDefaultsDeviceProfileStore(userID: app.userID)) }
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
                    UserAvatar(person: app.youMe, size: 44)
                    VStack(alignment: .leading, spacing: 2) {
                        if let name = app.profile?.displayName ?? app.profile?.username, !name.isEmpty {
                            Text(verbatim: name).font(.headline)
                        } else {
                            Text("settings.account.noName").font(.headline)
                        }
                        Text("settings.profile.edit")
                            .font(.subheadline)
                            .foregroundStyle(Color.fadioInk2)
                    }
                }
                .padding(.vertical, 4)
                .accessibilityElement(children: .combine)
            }
        }
        .listRowBackground(Color.fadioSurface)
    }

    private func notificationsSection(_ device: DeviceProfileModel) -> some View {
        Section {
            NavigationLink { NotificationSettingsView(model: device) } label: {
                SettingsRowLabel("settings.notifications.title", symbol: "bell.badge", color: .fadioAmber)
            }
        }
        .listRowBackground(Color.fadioSurface)
    }

    /// Cycle et vacances : gardés sur cet iPhone, faute de route côté serveur.
    private func deviceSection(_ device: DeviceProfileModel) -> some View {
        Section {
            NavigationLink { CycleView(model: device) } label: {
                SettingsRowLabel("settings.cycle.title", symbol: "drop", color: .fadioCoral)
            }
            NavigationLink { VacationView(model: device) } label: {
                SettingsRowLabel("settings.vacation.title", symbol: "beach.umbrella", color: .fadioSky)
            }
        } header: {
            Text("settings.section.device")
        } footer: {
            Text("settings.section.device.footer")
        }
        .listRowBackground(Color.fadioSurface)
    }

    private var syncSection: some View {
        Section {
            LabeledContent("settings.sync.pending") { Text(app.pendingCount, format: .number) }
            if app.failedCount > 0 {
                Button {
                    showsSync = true
                } label: {
                    LabeledContent("settings.sync.failed") {
                        Text(app.failedCount, format: .number).foregroundStyle(Color.fadioCoralText)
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
        .listRowBackground(Color.fadioSurface)
    }
}

/// Unités, format de date, objectif d'eau : des gestes, enregistrés même hors ligne.
/// Les œuvres d'autres auteurs utilisées dans l'app, avec leur licence.
private struct CreditsView: View {
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: FadioSpacing.l) {
                section("settings.credits.drawings") { Text("settings.credits.drawings.body") }
                section("settings.credits.instructions") { Text(verbatim: ExerciseTexts.licence) }
                section("settings.credits.bodyMap") { Text(verbatim: BodyMapPaths.licence) }
            }
            .textSelection(.enabled)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding()
        }
        .background(Color.fadioBackground)
        .navigationTitle("settings.credits")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func section(_ title: LocalizedStringKey, text: () -> Text) -> some View {
        VStack(alignment: .leading, spacing: FadioSpacing.xs) {
            Text(title)
                .font(.headline)
                .foregroundStyle(Color.fadioInk)
                .accessibilityAddTraits(.isHeader)
            text()
                .font(.footnote)
                .foregroundStyle(Color.fadioInk2)
        }
    }
}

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
                    .foregroundStyle(Color.fadioCoralText)
            }
        } header: {
            Text("settings.section.preferences")
        } footer: {
            Text("settings.preferences.footer")
        }
        .listRowBackground(Color.fadioSurface)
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
                Text(verbatim: deleteError).foregroundStyle(Color.fadioCoralText)
            } else if !app.isOnline {
                Text("settings.delete.offline")
            } else {
                Text("settings.delete.footer")
            }
        }
        .listRowBackground(Color.fadioSurface)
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
            HealthWorkoutsHub.controller.configure(userID: nil)
            dismiss()
        } catch {
            deleteError = error.userMessage
        }
    }
}
