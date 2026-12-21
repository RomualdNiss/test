import SwiftUI
import UniformTypeIdentifiers
import FadioFeatures

/// Mes données : export (partagé depuis un fichier temporaire), import vérifié avant écriture, suppression du compte.
struct DataView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.fadioContext) private var context
    @State private var model = DataModel()
    @State private var importKind: DataModel.ImportKind = .journal
    @State private var showsImporter = false
    @State private var fileIssue: DataModel.FileIssue?

    var body: some View {
        Form {
            exportSection
            importSection
            DeleteAccountSection()
            if !app.isOnline {
                Section { SettingsOnlineOnlyNote() }
                .listRowBackground(Color.fadioSurface)
            }
        }
        .settingsFormStyle()
        .navigationTitle(Text("settings.data.title"))
        .navigationBarTitleDisplayMode(.inline)
        .onDisappear { model.cleanUpExport() }
        .fileImporter(isPresented: $showsImporter, allowedContentTypes: [.json]) { result in
            guard case .success(let url) = result else { return }
            Task { await importFile(at: url) }
        }
    }

    // MARK: Export

    private var exportSection: some View {
        Section {
            ForEach(ExportKind.allCases, id: \.self) { kind in
                Button {
                    Task { await model.export(kind, today: context.today, using: context.reader) }
                } label: {
                    HStack {
                        Label(kind == .journal ? LocalizedStringKey("settings.data.export.journal") : "settings.data.export.full",
                              systemImage: kind == .journal ? "book" : "archivebox")
                        Spacer()
                        if model.exporting == kind { ProgressView() }
                    }
                }
                .frame(minHeight: 44)
                .disabled(model.exporting != nil || !app.isOnline)
            }
            if let file = model.exportedFile {
                ShareLink(item: file) {
                    Label("settings.data.share \(file.lastPathComponent)", systemImage: "square.and.arrow.up")
                }
                .frame(minHeight: 44)
            }
            if let error = model.exportError {
                Text(verbatim: error.userMessage).foregroundStyle(Color.fadioCoralText)
            }
        } header: {
            Text("settings.data.export")
        } footer: {
            Text("settings.data.export.footer")
        }
        .listRowBackground(Color.fadioSurface)
    }

    // MARK: Import

    private var importSection: some View {
        Section {
            Picker("settings.data.import.kind", selection: $importKind) {
                Text("settings.data.import.journal").tag(DataModel.ImportKind.journal)
                Text("settings.data.import.full").tag(DataModel.ImportKind.full)
            }
            importState
            if let fileIssue {
                SettingsFieldMessage(issue: fileIssue.settingsMessageKey, serverRefused: false)
            }
        } header: {
            Text("settings.data.import")
        } footer: {
            Text(importKind == .full ? LocalizedStringKey("settings.data.import.full.footer") : "settings.data.import.footer")
        }
        .listRowBackground(Color.fadioSurface)
    }

    @ViewBuilder
    private var importState: some View {
        switch model.importState {
        case .idle:
            chooseFileButton
        case .validating, .importing:
            HStack {
                ProgressView()
                Text(model.importState == .validating ? LocalizedStringKey("settings.data.import.validating") : "settings.data.import.importing")
                    .foregroundStyle(.secondary)
            }
            .accessibilityElement(children: .combine)
        case .validated(let result):
            ImportResultView(result: result, isCheck: true)
            if model.canConfirmImport {
                Button("settings.data.import.confirm") { Task { await model.confirmImport(using: context.reader) } }
                    .frame(minHeight: 44)
                    .disabled(!app.isOnline)
            }
            Button("action.cancel", role: .cancel) { model.resetImport() }
                .frame(minHeight: 44)
        case .imported(let result):
            ImportResultView(result: result, isCheck: false)
            Button("action.done") {
                model.resetImport()
                Task { await app.flush() }
            }
            .frame(minHeight: 44)
        case .failed(let error):
            Text(verbatim: error.userMessage).foregroundStyle(Color.fadioCoralText)
            chooseFileButton
        }
    }

    private var chooseFileButton: some View {
        Button {
            fileIssue = nil
            showsImporter = true
        } label: {
            Label("settings.data.import.choose", systemImage: "doc.badge.plus")
        }
        .frame(minHeight: 44)
        .disabled(!app.isOnline)
    }

    private func importFile(at url: URL) async {
        let accessing = url.startAccessingSecurityScopedResource()
        defer { if accessing { url.stopAccessingSecurityScopedResource() } }
        guard let data = try? Data(contentsOf: url) else {
            fileIssue = .empty
            return
        }
        if let issue = DataModel.check(data) {
            fileIssue = issue
            return
        }
        fileIssue = nil
        await model.validate(data, kind: importKind, using: context.reader)
    }
}

/// Le compte rendu d'une vérification ou d'un import.
private struct ImportResultView: View {
    let result: ImportResult
    let isCheck: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if result.succeeded {
                Label(isCheck ? LocalizedStringKey("settings.data.import.valid") : "settings.data.import.done",
                      systemImage: "checkmark.circle.fill")
                    .foregroundStyle(Color.fadioSuccessText)
            } else {
                Label("settings.data.import.invalid", systemImage: "xmark.octagon.fill")
                    .foregroundStyle(Color.fadioCoralText)
            }
            if let count = result.imported {
                Text("settings.data.import.count \(count)")
            }
            if let skipped = result.skipped, skipped > 0 {
                Text("settings.data.import.skipped \(skipped)").foregroundStyle(.secondary)
            }
            if result.duplicate {
                Text("settings.data.import.duplicate").foregroundStyle(.secondary)
            }
            ForEach(Array(result.errors.prefix(5).enumerated()), id: \.offset) { item in
                Text(verbatim: "• \(item.element)").font(.footnote).foregroundStyle(Color.fadioCoralText)
            }
            ForEach(Array(result.warnings.prefix(5).enumerated()), id: \.offset) { item in
                Text(verbatim: "• \(item.element)").font(.footnote).foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .combine)
    }
}
