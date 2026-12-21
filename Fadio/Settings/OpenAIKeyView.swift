import SwiftUI
import FadioFeatures

/// La clé OpenAI du compte. Jamais réaffichée : on sait seulement qu'une clé est enregistrée.
struct OpenAIKeyView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.fadioContext) private var context
    @Environment(\.scenePhase) private var scenePhase
    @State private var model = OpenAIKeyModel()
    @State private var confirmRemove = false
    @FocusState private var fieldFocused: Bool

    var body: some View {
        Form {
            Section {
                Text("settings.openai.explanation")
                Label("settings.openai.use.photo", systemImage: "camera")
                Label("settings.openai.use.text", systemImage: "text.bubble")
                Label("settings.openai.use.insights", systemImage: "doc.text.magnifyingglass")
            } header: {
                Text("settings.openai.why")
            }
            .listRowBackground(Color.fadioSurface)

            Section {
                statusRow
            } header: {
                Text("settings.openai.status")
            }
            .listRowBackground(Color.fadioSurface)

            Section {
                SecureField("settings.openai.placeholder", text: $model.input)
                    .textContentType(.password)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .focused($fieldFocused)
                    .submitLabel(.done)
                    .onSubmit { Task { await save() } }
                if !model.input.isEmpty, let issue = model.issue {
                    SettingsFieldMessage(issue: issue.settingsMessageKey, serverRefused: false)
                } else if model.looksUnusual {
                    Label("settings.openai.unusual", systemImage: "info.circle")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                if model.errors.has("openaiApiKey") {
                    SettingsFieldMessage(issue: nil, serverRefused: true)
                } else if let error = model.errors.error {
                    Text(verbatim: error.userMessage)
                        .font(.footnote)
                        .foregroundStyle(Color.fadioCoralText)
                }
                Button {
                    Task { await save() }
                } label: {
                    if model.isWorking {
                        ProgressView()
                    } else {
                        Text(model.status == .saved ? LocalizedStringKey("settings.openai.replace") : "settings.openai.save")
                    }
                }
                .frame(minHeight: 44)
                .disabled(!model.canSave || !app.isOnline)
            } header: {
                Text(model.status == .saved ? LocalizedStringKey("settings.openai.newKey") : "settings.openai.addKey")
            } footer: {
                Text("settings.openai.footer")
            }
            .listRowBackground(Color.fadioSurface)

            if model.status == .saved {
                Section {
                    Button("settings.openai.remove", role: .destructive) { confirmRemove = true }
                        .frame(minHeight: 44)
                        .disabled(model.isWorking || !app.isOnline)
                }
                .listRowBackground(Color.fadioSurface)
            }
            if !app.isOnline {
                Section { SettingsOnlineOnlyNote() }
                .listRowBackground(Color.fadioSurface)
            }
        }
        .settingsFormStyle()
        .navigationTitle(Text("settings.openai.title"))
        .navigationBarTitleDisplayMode(.inline)
        .task { await model.load(using: context.reader) }
        .onDisappear { model.forgetInput() }
        .onChange(of: scenePhase) { _, phase in
            // Rien de tapé ne reste à l'écran quand l'app passe en arrière-plan.
            if phase != .active { model.forgetInput() }
        }
        .confirmationDialog(Text("settings.openai.remove.confirm"), isPresented: $confirmRemove, titleVisibility: .visible) {
            Button("settings.openai.remove", role: .destructive) {
                Task { await model.remove(using: context.reader) }
            }
            Button("action.cancel", role: .cancel) {}
        } message: {
            Text("settings.openai.remove.message")
        }
    }

    @ViewBuilder
    private var statusRow: some View {
        switch model.status {
        case .unknown, .loading:
            HStack {
                ProgressView()
                Text("state.loading").foregroundStyle(.secondary)
            }
            .accessibilityElement(children: .combine)
        case .none:
            Label("settings.openai.status.none", systemImage: "key.slash")
        case .saved:
            Label("settings.openai.status.saved", systemImage: "checkmark.seal.fill")
                .foregroundStyle(Color.fadioSuccessText)
        case .failed(let error):
            VStack(alignment: .leading, spacing: 8) {
                Text(verbatim: error.userMessage)
                Button("action.retry") { Task { await model.load(using: context.reader) } }
                    .frame(minHeight: 44)
            }
        }
    }

    private func save() async {
        guard model.canSave else { return }
        fieldFocused = false
        await model.save(using: context.reader)
    }
}
