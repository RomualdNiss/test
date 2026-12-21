import SwiftUI
import FadioFeatures

/// Amis, demandes reçues et envoyées, recherche d'utilisateurs.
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

    var body: some View {
        Group {
            if !query.trimmingCharacters(in: .whitespaces).isEmpty {
                searchList
            } else {
                YouLoadableContent(state: model.state, isEmpty: { $0.friends.isEmpty && $0.received.isEmpty && $0.sent.isEmpty },
                                retry: { await model.load() }) {
                    YouEmptyView(title: "you.friends.empty.title", message: "you.friends.empty.message", symbol: "person.2")
                } content: { state, stale in
                    friendsList(state, stale: stale)
                }
            }
        }
        .scrollContentBackground(.hidden)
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
        .searchable(text: $query, prompt: Text("you.friends.search.prompt"))
        .textInputAutocapitalization(.never)
        .autocorrectionDisabled()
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

    private func friendsList(_ state: FriendsState, stale: Bool) -> some View {
        List {
            if stale { YouStaleNote() }
            if !state.received.isEmpty {
                Section("you.friends.received") {
                    ForEach(state.received) { request in
                        VStack(alignment: .leading, spacing: 8) {
                            YouPersonLine(person: request.person)
                            HStack {
                                Button("you.friends.accept") { Task { await model.accept(request, label: YouSyncLabel.friend) } }
                                    .buttonStyle(.fadioSecondary)
                                Button("you.friends.decline") { Task { await model.decline(request, label: YouSyncLabel.friend) } }
                                    .buttonStyle(.bordered)
                            }
                            .frame(minHeight: 44)
                        }
                    }
                }
            }
            if !state.friends.isEmpty {
                Section("you.friends.list \(state.friends.count)") {
                    ForEach(state.friends) { person in
                        NavigationLink(value: YouSheet.profile(userId: person.id)) {
                            YouPersonLine(person: person)
                        }
                        .swipeActions {
                            Button("you.friends.remove", systemImage: "person.badge.minus", role: .destructive) { removing = person }
                            Button("you.friends.block", systemImage: "hand.raised") { blocking = person }
                        }
                        .contextMenu {
                            Button("you.friends.remove", systemImage: "person.badge.minus", role: .destructive) { removing = person }
                            Button("you.friends.block", systemImage: "hand.raised") { blocking = person }
                            Button("you.report.action", systemImage: "flag") { reporting = person }
                        }
                        .accessibilityActions {
                            Button("you.friends.remove") { removing = person }
                            Button("you.friends.block") { blocking = person }
                            Button("you.report.action") { reporting = person }
                        }
                    }
                }
            }
            if !state.sent.isEmpty || !state.pendingInvites.isEmpty {
                Section("you.friends.sent") {
                    ForEach(state.sent) { request in
                        YouPersonLine(person: request.person, detail: "you.friends.waiting")
                    }
                    ForEach(state.pendingInvites, id: \.self) { username in
                        YouPersonLine(person: PersonRow(id: "invite-\(username)", username: username), detail: "you.friends.sending")
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var searchList: some View {
        let friends = model.value
        List {
            switch model.searchResults {
            case .idle:
                Text("you.friends.search.hint")
                    .foregroundStyle(.secondary)
            case .loading(.none):
                ProgressView()
                    .frame(maxWidth: .infinity)
                    .accessibilityLabel(Text("state.loading"))
            case .failed(let error, .none):
                Text(verbatim: error.userMessage)
                    .foregroundStyle(.secondary)
            default:
                let results = model.searchResults.value ?? []
                if results.isEmpty {
                    Text("you.friends.search.none")
                        .foregroundStyle(.secondary)
                }
                ForEach(results) { person in
                    HStack {
                        YouPersonLine(person: person)
                        Spacer()
                        switch friends.relation(to: person) {
                        case .friend:
                            Text("you.friends.relation.friend").foregroundStyle(.secondary).font(.footnote)
                        case .requestSent:
                            Text("you.friends.relation.sent").foregroundStyle(.secondary).font(.footnote)
                        case .requestReceived:
                            if let request = friends.received.first(where: { $0.person?.id == person.id }) {
                                Button("you.friends.accept") { Task { await model.accept(request, label: YouSyncLabel.friend) } }
                                    .buttonStyle(.borderedProminent)
                            }
                        case .none:
                            Button("you.friends.add") { Task { await model.invite(person, label: YouSyncLabel.friend) } }
                                .buttonStyle(.bordered)
                                .disabled(person.username == nil)
                        }
                    }
                    .frame(minHeight: 44)
                }
            }
        }
    }
}

/// Avatar, nom et pseudo sur une ligne.
struct YouPersonLine: View {
    let person: PersonRow?
    var detail: LocalizedStringKey?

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
                if let detail {
                    Text(detail)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .accessibilityElement(children: .combine)
        .frame(minHeight: 44)
    }
}

/// Le profil d'une autre personne : son activité et ses publications.
struct YouFriendProfileView: View {
    let userID: String
    @Environment(\.fadioContext) private var context

    var body: some View {
        FriendProfileContent(model: FriendProfileModel(userID: userID, context: context))
    }
}

private struct FriendProfileContent: View {
    @State private var model: FriendProfileModel
    @Environment(AppModel.self) private var app

    init(model: FriendProfileModel) {
        _model = State(wrappedValue: model)
    }

    var body: some View {
        YouLoadableContent(state: model.summary, isEmpty: { _ in false }, retry: { await model.load() }) {
            EmptyView()
        } content: { summary, stale in
            List {
                if stale { YouStaleNote() }
                Section {
                    HStack(spacing: 14) {
                        YouAvatar(person: summary.user.map(PersonRow.init), size: 64)
                        VStack(alignment: .leading, spacing: 4) {
                            YouPersonName(person: summary.user.map(PersonRow.init))
                                .font(.title3.weight(.bold))
                            if let bio = summary.user?.bio, !bio.isEmpty {
                                Text(verbatim: bio)
                                    .font(.subheadline)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                    .accessibilityElement(children: .combine)
                    if let count = summary.workoutsCount {
                        LabeledContent("you.profile.workouts") { Text(count, format: .number) }
                    }
                    if let streak = summary.currentStreak {
                        LabeledContent("you.profile.streak") { Text("you.days \(streak)") }
                    }
                    if let last = SocialTime.date(summary.lastWorkoutAt) {
                        LabeledContent("you.profile.lastWorkout") { YouRelativeTime(date: last) }
                    }
                }
                Section("you.profile.posts") {
                    let posts = model.posts.value ?? []
                    if posts.isEmpty {
                        Text(model.posts.isLoading ? LocalizedStringKey("state.loading") : LocalizedStringKey("you.profile.noPosts"))
                            .foregroundStyle(.secondary)
                    }
                    ForEach(posts) { post in
                        VStack(alignment: .leading, spacing: 6) {
                            YouRelativeTime(date: SocialTime.date(post.createdAt))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            if let content = post.content, !content.isEmpty {
                                Text(verbatim: content)
                            }
                            if let workout = post.workout {
                                SocialWorkoutCard(workout: workout, postID: post.id)
                            }
                            NavigationLink(value: YouSheet.comments(postId: post.id)) {
                                Text("you.post.comments \(post.commentCount ?? 0)")
                                    .font(.subheadline)
                            }
                        }
                    }
                }
            }
        }
        .navigationTitle(Text(verbatim: model.summary.value?.user.flatMap { PersonRow($0).title } ?? ""))
        .navigationBarTitleDisplayMode(.inline)
        .task(id: app.syncGeneration) { await model.load() }
    }
}
