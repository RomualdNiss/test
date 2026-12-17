import SwiftUI

/// Chargement : un indicateur, annoncé par VoiceOver.
struct LoadingStateView: View {
    var body: some View {
        ProgressView()
            .controlSize(.large)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .accessibilityLabel(Text("state.loading"))
    }
}

/// Erreur : ce qui s'est passé, et un bouton pour réessayer.
struct ErrorStateView: View {
    let message: String
    let retry: () async -> Void

    var body: some View {
        ContentUnavailableView {
            Label("state.error.title", systemImage: "exclamationmark.triangle")
        } description: {
            Text(verbatim: message)
        } actions: {
            Button("action.retry") { Task { await retry() } }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
        }
    }
}

/// Bandeau hors ligne : rassure, les gestes sont gardés.
struct OfflineBanner: View {
    let pendingCount: Int

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "wifi.slash")
                .accessibilityHidden(true)
            if pendingCount > 0 {
                Text("sync.offline.pending \(pendingCount)")
            } else {
                Text("sync.offline")
            }
        }
        .font(.footnote.weight(.semibold))
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(.thinMaterial, in: Capsule())
        .accessibilityElement(children: .combine)
    }
}

struct MissingConfigView: View {
    let keys: [String]

    var body: some View {
        ContentUnavailableView {
            Label("config.missing.title", systemImage: "gearshape.2")
        } description: {
            VStack(spacing: 8) {
                Text("config.missing.message")
                Text(verbatim: keys.joined(separator: ", "))
                    .font(.footnote.monospaced())
            }
        }
    }
}
