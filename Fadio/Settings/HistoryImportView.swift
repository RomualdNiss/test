import SwiftUI
import UniformTypeIdentifiers
import FadioFeatures

/// Importer un historique : export CSV de MyFitnessPal (repas) ou de Hevy (séances).
/// Le fichier est lu sur l'iPhone, résumé, puis envoyé d'un coup après confirmation.
struct HistoryImportView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.fadioContext) private var context
    @State private var model = HistoryImportModel()
    @State private var source: HistoryImportModel.Source
    @State private var showsImporter = false

    /// `initialSource` : la source présélectionnée (la ligne Hevy du profil ouvre l'import Hevy).
    init(initialSource: HistoryImportModel.Source = .myFitnessPal) {
        _source = State(initialValue: initialSource)
    }

    var body: some View {
        Form {
            Section {
                Picker("settings.imports.source", selection: $source) {
                    Text("settings.imports.myFitnessPal").tag(HistoryImportModel.Source.myFitnessPal)
                    Text("settings.imports.hevy").tag(HistoryImportModel.Source.hevy)
                }
                .pickerStyle(.segmented)
                .listRowBackground(Color.clear)
                // Section mixte : le fond se pose ligne par ligne pour garder le sélecteur transparent.
                Text(source == .myFitnessPal ? LocalizedStringKey("settings.imports.myFitnessPal.help") : "settings.imports.hevy.help")
                    .font(.subheadline)
                    .foregroundStyle(Color.fadioInk2)
                    .listRowBackground(Color.fadioSurface)
                Button {
                    showsImporter = true
                } label: {
                    SettingsRowLabel("settings.imports.choose", symbol: "doc.badge.plus", color: .fadioViolet)
                }
                .disabled(isSending)
                .listRowBackground(Color.fadioSurface)
            } footer: {
                Text("settings.imports.footer")
            }
            statusSection
            if !app.isOnline {
                Section { SettingsOnlineOnlyNote() }
                .listRowBackground(Color.fadioSurface)
            }
        }
        .settingsFormStyle()
        .navigationTitle(Text("settings.imports.title"))
        .navigationBarTitleDisplayMode(.inline)
        .onChange(of: source) { model.reset() }
        .fileImporter(isPresented: $showsImporter, allowedContentTypes: [.commaSeparatedText, .plainText]) { result in
            guard case .success(let url) = result else { return }
            read(url)
        }
    }

    private var isSending: Bool {
        if case .sending = model.state { return true }
        return false
    }

    @ViewBuilder
    private var statusSection: some View {
        switch model.state {
        case .idle:
            EmptyView()
        case .ready(let kind, let count, let days):
            Section {
                Label {
                    if kind == .myFitnessPal {
                        Text("settings.imports.ready.meals \(count) \(days)")
                    } else {
                        Text("settings.imports.ready.sessions \(count) \(days)")
                    }
                } icon: {
                    FadioIconBadge(systemName: "checkmark", color: .fadioSuccess)
                }
                .listRowBackground(Color.fadioSurface)
                Button("settings.imports.send") {
                    Task { await model.send(using: context.reader) }
                }
                .buttonStyle(.fadioPrimary)
                .listRowBackground(Color.clear)
                .disabled(!app.isOnline)
            } footer: {
                Text("settings.imports.ready.footer")
            }
        case .sending:
            Section {
                HStack(spacing: FadioSpacing.s) {
                    ProgressView()
                    Text("settings.imports.sending")
                }
                .frame(minHeight: 44)
            }
            .listRowBackground(Color.fadioSurface)
        case .done(let kind, let count):
            Section {
                Label {
                    if kind == .myFitnessPal {
                        Text("settings.imports.done.meals \(count)")
                    } else {
                        Text("settings.imports.done.sessions \(count)")
                    }
                } icon: {
                    FadioIconBadge(systemName: "checkmark.circle.fill", color: .fadioSuccess)
                }
                .foregroundStyle(Color.fadioSuccessText)
            }
            .listRowBackground(Color.fadioSurface)
        case .failed(let issue):
            Section {
                Text(issueText(issue))
                    .foregroundStyle(Color.fadioCoralText)
            }
            .listRowBackground(Color.fadioSurface)
        case .serverFailed(let error):
            Section {
                Text(verbatim: error.userMessage)
                    .foregroundStyle(Color.fadioCoralText)
                Button("settings.imports.choose") { showsImporter = true }
                    .frame(minHeight: 44)
            }
            .listRowBackground(Color.fadioSurface)
        }
    }

    private func issueText(_ issue: HistoryImportIssue) -> LocalizedStringKey {
        switch issue {
        case .empty: return "settings.imports.issue.empty"
        case .unrecognized: return "settings.imports.issue.unrecognized"
        case .noRows: return "settings.imports.issue.noRows"
        case .tooLarge: return "settings.imports.issue.tooLarge"
        }
    }

    private func read(_ url: URL) {
        let accessing = url.startAccessingSecurityScopedResource()
        defer { if accessing { url.stopAccessingSecurityScopedResource() } }
        let data = (try? Data(contentsOf: url)) ?? Data()
        model.read(data, as: source)
    }
}
