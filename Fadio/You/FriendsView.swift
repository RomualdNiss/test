import SwiftUI
import FadioFeatures

/// Mes amis et les demandes, avec la même recherche que « Ajouter un ami ».
struct YouFriendsView: View {
    @Environment(\.fadioContext) private var context
    @Environment(AppModel.self) private var app

    var body: some View {
        FriendsContent(model: FriendsModel(context: context, currentUserID: app.profile?.id))
    }
}

private struct FriendsContent: View {
    @State private var model: FriendsModel
    @State private var query = ""
    @State private var removing: PersonRow?
    @State private var blocking: PersonRow?
    @State private var reporting: PersonRow?
    @Environment(AppModel.self) private var app
    @Environment(AppRouter.self) private var router

    init(model: FriendsModel) {
        _model = State(wrappedValue: model)
    }

    private var isSearching: Bool { !query.trimmingCharacters(in: .whitespaces).isEmpty }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: FadioSpacing.m) {
                SocialSearchField(text: $query)
                if isSearching {
                    SocialSearchResults(model: model, query: query)
                } else {
                    people
                }
            }
            .padding(FadioSpacing.m)
        }
        .scrollDismissesKeyboard(.interactively)
        .background(.fadioBackground)
        .navigationTitle("you.friends.title")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button {
                    router.present(.social(.invite))
                } label: {
                    Image(systemName: "person.badge.plus")
                        .frame(width: 44, height: 44)
                }
                .accessibilityLabel(Text("social.invite.title"))
            }
        }
        .task(id: query) {
            // Petite pause : on ne cherche pas à chaque lettre.
            try? await Task.sleep(for: .milliseconds(350))
            guard !Task.isCancelled else { return }
            await model.search(query)
        }
        .task(id: app.syncGeneration) { await model.load() }
        .youWriteErrorAlert($model.writeError)
        .confirmationDialog("you.friends.remove.confirm", isPresented: binding($removing), titleVisibility: .visible, presenting: removing) { person in
            Button("you.friends.remove", role: .destructive) { Task { await model.remove(person, label: YouSyncLabel.friend) } }
            Button("action.cancel", role: .cancel) {}
        }
        .confirmationDialog("you.friends.block.confirm", isPresented: binding($blocking), titleVisibility: .visible, presenting: blocking) { person in
            Button("you.friends.block", role: .destructive) { Task { await model.block(person, label: YouSyncLabel.friend) } }
            Button("action.cancel", role: .cancel) {}
        } message: { _ in
            Text("you.friends.block.message")
        }
        .youReportDialog(isPresented: binding($reporting)) { reason in
            if let person = reporting { Task { await model.report(person, reason: reason, label: YouSyncLabel.report) } }
        }
    }

    private func binding(_ item: Binding<PersonRow?>) -> Binding<Bool> {
        Binding(get: { item.wrappedValue != nil }, set: { if !$0 { item.wrappedValue = nil } })
    }

    private var people: some View {
        YouLoadableContent(state: model.state,
                           isEmpty: { $0.friends.isEmpty && $0.received.isEmpty && $0.sent.isEmpty && $0.pendingInvites.isEmpty },
                           retry: { await model.load() }) {
            FadioEmptyCard(pose: .hello, title: "you.friends.empty.title", message: "you.friends.empty.message") {
                Button("social.invite.title") { router.present(.social(.invite)) }
                    .buttonStyle(.fadioPrimary)
            }
        } content: { state, stale in
            VStack(alignment: .leading, spacing: FadioSpacing.m) {
                if stale { YouStaleNote() }
                SocialReceivedRequests(model: model)
                if !state.friends.isEmpty {
                    VStack(alignment: .leading, spacing: FadioSpacing.xs) {
                        SocialPeopleTitle(title: Text("you.friends.list \(state.friends.count)"))
                        FadioCard(spacing: 0) {
                            ForEach(state.friends) { person in
                                if person.id != state.friends.first?.id { Divider() }
                                SocialPersonRow(person: person) { menu(person) }
                            }
                        }
                    }
                }
                SocialSentRequests(model: model)
            }
        }
    }

    private func menu(_ person: PersonRow) -> some View {
        Menu {
            Button("you.friends.remove", systemImage: "person.badge.minus", role: .destructive) { removing = person }
            Button("you.friends.block", systemImage: "hand.raised") { blocking = person }
            Button("you.report.action", systemImage: "flag") { reporting = person }
        } label: {
            Image(systemName: "ellipsis")
                .font(.body.weight(.bold))
                .foregroundStyle(.fadioInk2)
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .accessibilityLabel(Text("you.post.more"))
    }
}

/// Avatar, nom et pseudo sur une ligne.
struct YouPersonLine: View {
    let person: PersonRow?

    var body: some View {
        HStack(spacing: 12) {
            YouAvatar(person: person, size: 36)
            VStack(alignment: .leading, spacing: 2) {
                YouPersonName(person: person)
                    .font(.body.weight(.medium))
                if let username = person?.username, person?.name != nil {
                    Text(verbatim: "@\(username)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .accessibilityElement(children: .combine)
        .frame(minHeight: 44)
    }
}
