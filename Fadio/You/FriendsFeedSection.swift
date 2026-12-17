import SwiftUI
import FadioFeatures

/// Le fil des amis, réutilisable (onglet Aujourd'hui, onglet Toi). Contrat : `FriendsFeedSection(limit:)`.
/// À poser dans un `ScrollView`/`VStack` (pas dans une `List`) ; il se charge seul et suit la synchronisation.
struct FriendsFeedSection: View {
    let limit: Int
    @Environment(\.fadioContext) private var context
    @Environment(AppModel.self) private var app

    var body: some View {
        FriendsFeedContent(model: FeedModel(context: context, currentUserID: app.profile?.id, pageSize: max(limit, 1)),
                           limit: limit)
    }
}

private struct FriendsFeedContent: View {
    @State private var model: FeedModel
    let limit: Int
    @Environment(AppModel.self) private var app
    @Environment(AppRouter.self) private var router

    init(model: FeedModel, limit: Int) {
        _model = State(wrappedValue: model)
        self.limit = limit
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("you.feed.title")
                    .font(.title3.weight(.bold))
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                Button("you.feed.friends") { router.present(.you(.friends)) }
                    .frame(minHeight: 44)
            }
            if model.state.isStale { YouStaleNote() }
            switch model.state {
            case .idle, .loading(.none):
                ProgressView()
                    .frame(maxWidth: .infinity, minHeight: 88)
                    .accessibilityLabel(Text("state.loading"))
            case .failed(let error, .none):
                VStack(alignment: .leading, spacing: 8) {
                    Text(verbatim: error.userMessage)
                        .foregroundStyle(.secondary)
                    Button("action.retry") { Task { await model.load() } }
                        .frame(minHeight: 44)
                }
            default:
                if model.items.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("you.feed.empty")
                            .foregroundStyle(.secondary)
                        Button("you.feed.findFriends") { router.present(.you(.friends)) }
                            .buttonStyle(.bordered)
                            .frame(minHeight: 44)
                    }
                } else {
                    ForEach(model.items.prefix(limit)) { item in
                        YouPostCard(item: item, model: model)
                    }
                }
            }
        }
        .task(id: app.syncGeneration) { await model.load() }
        .youWriteErrorAlert($model.writeError)
    }
}

/// Une publication : auteur, texte, séance partagée, réactions, commentaires, menu (supprimer ou signaler).
struct YouPostCard: View {
    let item: FeedItem
    let model: FeedModel
    @Environment(AppRouter.self) private var router
    @State private var confirmDelete = false
    @State private var showReport = false

    private var author: PersonRow? { (item.author ?? item.post?.author).map(PersonRow.init) }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                Button {
                    if let id = author?.id { router.present(.you(.profile(userId: id))) }
                } label: {
                    HStack(spacing: 10) {
                        YouAvatar(person: author, size: 36)
                        VStack(alignment: .leading, spacing: 2) {
                            YouPersonName(person: author)
                                .font(.subheadline.weight(.semibold))
                            YouRelativeTime(date: SocialTime.date(item.createdAt))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityElement(children: .combine)
                .accessibilityHint(Text("you.post.authorHint"))
                Spacer()
                Menu {
                    if model.isMine(item) {
                        Button("you.post.delete", systemImage: "trash", role: .destructive) { confirmDelete = true }
                    } else {
                        Button("you.report.action", systemImage: "flag") { showReport = true }
                    }
                } label: {
                    Image(systemName: "ellipsis")
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel(Text("you.post.more"))
            }

            if let content = item.content ?? item.post?.content, !content.isEmpty {
                Text(verbatim: content)
                    .font(.body)
                    .fixedSize(horizontal: false, vertical: true)
            }

            if let workout = item.workout {
                YouSharedWorkoutBadge(workout: workout)
            }

            ViewThatFits(in: .horizontal) {
                HStack {
                    reactions
                    Spacer(minLength: 8)
                    commentsButton
                }
                VStack(alignment: .leading, spacing: 8) {
                    reactions
                    commentsButton
                }
            }
        }
        .padding()
        .background(Color("Surface"), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .confirmationDialog("you.post.delete.confirm", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("you.post.delete", role: .destructive) {
                Task { await model.delete(item, label: YouSyncLabel.post) }
            }
            Button("action.cancel", role: .cancel) {}
        }
        .youReportDialog(isPresented: $showReport) { reason in
            Task { await model.report(item, reason: reason, label: YouSyncLabel.report) }
        }
    }

    private var reactions: some View {
        YouReactionBar(reactions: item.reactions) { type in
            Task { await model.toggleReaction(type, on: item, label: YouSyncLabel.reaction) }
        }
    }

    private var commentsButton: some View {
        Button {
            router.present(.you(.comments(postId: item.postId)))
        } label: {
            Label {
                Text("you.post.comments \(item.commentCount ?? 0)")
            } icon: {
                Image(systemName: "bubble.left")
            }
            .font(.subheadline)
            .frame(minHeight: 44)
        }
        .buttonStyle(.plain)
    }
}

/// Le résumé d'une séance partagée dans une publication (valeurs du serveur).
struct YouSharedWorkoutBadge: View {
    let workout: SharedWorkoutSummary

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "dumbbell.fill")
                .foregroundStyle(Color("Sky"))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                if let name = workout.name {
                    Text(verbatim: name).font(.subheadline.weight(.semibold))
                } else {
                    Text("you.workout.untitled").font(.subheadline.weight(.semibold))
                }
                HStack(spacing: 12) {
                    if let duration = workout.durationSec {
                        Text(Duration.seconds(duration), format: .units(allowed: [.hours, .minutes], width: .abbreviated))
                    }
                    if let sets = workout.setCount {
                        Text("you.workout.sets \(sets)")
                    }
                    if let volume = workout.totalVolumeKg {
                        Text(verbatim: Format.kg(volume))
                    }
                    if let prs = workout.prCount, prs > 0 {
                        Text("you.workout.prs \(prs)")
                            .foregroundStyle(Color("Coral"))
                    }
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color("Sky").opacity(0.1), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}
