import SwiftUI

/// Réglages du socle : synchronisation, déconnexion et suppression du compte.
struct SettingsView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var confirmDelete = false
    @State private var isDeleting = false
    @State private var deleteError: String?

    var body: some View {
        NavigationStack {
            Form {
                if let name = app.profile?.displayName ?? app.profile?.username {
                    Section("settings.account") {
                        LabeledContent("settings.account.name") { Text(verbatim: name) }
                    }
                }

                Section {
                    LabeledContent("settings.sync.pending") { Text(app.pendingCount, format: .number) }
                    if app.failedCount > 0 {
                        LabeledContent("settings.sync.failed") { Text(app.failedCount, format: .number) }
                    }
                    Button("settings.sync.now") { Task { await app.flush() } }
                        .frame(minHeight: 44)
                } header: {
                    Text("settings.sync")
                } footer: {
                    Text("settings.sync.footer")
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

                Section {
                    Button(role: .destructive) {
                        confirmDelete = true
                    } label: {
                        if isDeleting {
                            ProgressView()
                        } else {
                            Text("settings.delete")
                        }
                    }
                    .frame(minHeight: 44)
                    .disabled(isDeleting)
                } footer: {
                    if let deleteError {
                        Text(verbatim: deleteError).foregroundStyle(.red)
                    } else {
                        Text("settings.delete.footer")
                    }
                }
            }
            .navigationTitle(Text("settings.title"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("action.done") { dismiss() }
                }
            }
            .alert(Text("settings.delete.confirm.title"), isPresented: $confirmDelete) {
                Button("settings.delete.confirm.action", role: .destructive) {
                    Task { await deleteAccount() }
                }
                Button("action.cancel", role: .cancel) {}
            } message: {
                Text("settings.delete.confirm.message")
            }
        }
    }

    private func deleteAccount() async {
        isDeleting = true
        deleteError = nil
        defer { isDeleting = false }
        do {
            try await app.deleteAccount()
            dismiss()
        } catch {
            deleteError = error.userMessage
        }
    }
}
