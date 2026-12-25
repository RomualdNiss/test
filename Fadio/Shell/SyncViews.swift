import SwiftUI
import FadioCore

/// Petit bandeau : hors ligne, envois en attente ou refusés. Un appui ouvre le détail.
struct SyncBanner: View {
    @Environment(AppModel.self) private var model
    @State private var showsDetail = false

    var body: some View {
        Button {
            showsDetail = true
        } label: {
            HStack(spacing: 8) {
                Image(systemName: symbol)
                    .accessibilityHidden(true)
                Text(message)
                    .multilineTextAlignment(.leading)
                Spacer(minLength: 0)
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.bold))
                    .accessibilityHidden(true)
            }
            .font(.footnote.weight(.semibold))
            .foregroundStyle(model.failedCount > 0 ? Color("Coral") : Color.primary)
            .padding(.horizontal, 14)
            .frame(minHeight: 44)
            .background(.thinMaterial, in: Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityHint(Text("sync.banner.hint"))
        .sheet(isPresented: $showsDetail) {
            SyncDetailView()
                .environment(model)
        }
    }

    private var symbol: String {
        if model.failedCount > 0 { return "exclamationmark.triangle.fill" }
        return model.isOnline ? "arrow.triangle.2.circlepath" : "wifi.slash"
    }

    private var message: LocalizedStringKey {
        if model.failedCount > 0 { return "sync.failed \(model.failedCount)" }
        if !model.isOnline {
            return model.pendingCount > 0 ? "sync.offline.pending \(model.pendingCount)" : "sync.offline"
        }
        return "sync.pending \(model.pendingCount)"
    }
}

/// Le détail de la synchronisation : ce qui attend, ce que le serveur a refusé (réessayer ou abandonner).
struct SyncDetailView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section {
                    LabeledContent("sync.detail.network") {
                        Text(model.isOnline ? "sync.detail.online" : "sync.detail.offline")
                    }
                    LabeledContent("sync.detail.pending") {
                        Text(model.pendingCount, format: .number)
                    }
                    Button("sync.detail.retryNow") {
                        Task { await model.flush() }
                    }
                    .disabled(!model.isOnline || model.pendingCount == 0)
                }
                if model.failedWrites.isEmpty {
                    if model.pendingCount == 0 {
                        Section {
                            Label("sync.detail.allSent", systemImage: "checkmark.circle")
                                .foregroundStyle(Color("Success"))
                        }
                    }
                } else {
                    Section {
                        ForEach(model.failedWrites, id: \.id) { failed in
                            FailedWriteRow(failed: failed)
                        }
                    } header: {
                        Text("sync.detail.failed")
                    } footer: {
                        Text("sync.detail.failed.footer")
                    }
                }
            }
            .navigationTitle("sync.detail.title")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("action.done") { dismiss() }
                }
            }
            .task { await model.refreshQueueCounts() }
        }
    }
}

private struct FailedWriteRow: View {
    @Environment(AppModel.self) private var model
    let failed: FailedWrite

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            // Un libellé de geste est une clé du catalogue (sinon il s'affiche tel quel).
            Text(failed.write.label.map { LocalizedStringKey($0) } ?? fallbackTitle)
                .font(.body.weight(.semibold))
            Text(failed.failedAt, style: .relative)
                .font(.caption)
                .foregroundStyle(.secondary)
            HStack {
                Button("sync.detail.retry") {
                    Task { await model.retryFailed(failed.id) }
                }
                .buttonStyle(.bordered)
                Button("sync.detail.discard", role: .destructive) {
                    Task { await model.discardFailed(failed.id) }
                }
                .buttonStyle(.bordered)
            }
            .frame(minHeight: 44)
        }
        .padding(.vertical, 4)
    }

    /// Un geste sans libellé dit de quoi il parle, jamais son adresse technique.
    private var fallbackTitle: LocalizedStringKey {
        let path = failed.write.request.path
        if path.hasPrefix("/workouts") { return "sync.item.workout" }
        if path.hasPrefix("/nutrition") { return "sync.item.meal" }
        return "sync.item.other"
    }
}
