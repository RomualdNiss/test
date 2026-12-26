import SwiftUI
import FadioFeatures

/// Les commentaires d'une publication, avec la saisie en bas.
struct YouCommentsView: View {
    let postID: String
    @Environment(\.fadioContext) private var context
    @Environment(AppModel.self) private var app

    var body: some View {
        CommentsContent(model: CommentsModel(postID: postID, context: context, currentUser: app.youMe))
    }
}

private struct CommentsContent: View {
    @State private var model: CommentsModel
    @State private var draft = ""
    @State private var replyTo: CommentItem?
    @State private var editing: CommentItem?
    @State private var editText = ""
    @State private var reporting: CommentItem?
    @State private var deleting: CommentItem?
    @FocusState private var inputFocused: Bool
    @Environment(AppModel.self) private var app

    init(model: CommentsModel) {
        _model = State(wrappedValue: model)
    }

    var body: some View {
        YouLoadableContent(state: model.state, isEmpty: { $0.isEmpty }, retry: { await model.load() }) {
            FadioEmptyState(pose: .hello, title: "you.comments.empty.title", message: "you.comments.empty.message")
        } content: { items, stale in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: FadioSpacing.s) {
                    if stale { YouStaleNote() }
                    ForEach(CommentThread.groups(items)) { group in
                        FadioCard {
                            row(group.root)
                            if !group.replies.isEmpty { replies(group) }
                        }
                    }
                }
                .padding(FadioSpacing.m)
            }
            .scrollDismissesKeyboard(.interactively)
            .background(.fadioBackground)
        }
        .safeAreaInset(edge: .bottom) { composer }
        .navigationTitle("you.comments.title")
        .navigationBarTitleDisplayMode(.inline)
        .task(id: app.syncGeneration) { await model.load() }
        .youWriteErrorAlert($model.writeError)
        .alert("you.comments.edit.title", isPresented: Binding(get: { editing != nil }, set: { if !$0 { editing = nil } })) {
            TextField("you.comments.placeholder", text: $editText, axis: .vertical)
            Button("action.cancel", role: .cancel) {}
            Button("you.comments.edit.save") {
                if let item = editing {
                    let text = editText
                    Task { await model.edit(item, to: text, label: YouSyncLabel.comment) }
                }
            }
        }
        .confirmationDialog("you.comments.delete.confirm", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }), titleVisibility: .visible) {
            Button("you.comments.delete", role: .destructive) {
                if let item = deleting { Task { await model.delete(item, label: YouSyncLabel.comment) } }
            }
            Button("action.cancel", role: .cancel) {}
        }
        .youReportDialog(isPresented: Binding(get: { reporting != nil }, set: { if !$0 { reporting = nil } })) { reason in
            if let item = reporting { Task { await model.report(item, reason: reason, label: YouSyncLabel.report) } }
        }
    }

    private func row(_ item: CommentItem, inReplyTo parent: PersonRow? = nil) -> some View {
        CommentRow(item: item, parent: parent, isMine: model.isMine(item)) { target in
            Task { await model.react(target, on: item, label: YouSyncLabel.reaction) }
        } reply: {
            replyTo = item
            inputFocused = true
        } edit: {
            editText = item.content
            editing = item
        } delete: {
            deleting = item
        } report: {
            reporting = item
        }
    }

    /// Les réponses, en retrait derrière un trait violet : on voit d'un coup d'œil à quoi elles répondent.
    private func replies(_ group: CommentGroup) -> some View {
        VStack(alignment: .leading, spacing: FadioSpacing.s) {
            ForEach(group.replies) { reply in
                row(reply, inReplyTo: group.root.author)
            }
        }
        .padding(.leading, FadioSpacing.m)
        .overlay(alignment: .leading) {
            Capsule()
                .fill(Color.fadioViolet)
                .frame(width: 3)
                .accessibilityHidden(true)
        }
        .padding(.leading, FadioSpacing.s)
    }

    private var composer: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let replyTo {
                HStack {
                    Text("you.comments.replyingTo")
                    YouPersonName(person: replyTo.author)
                        .fontWeight(.semibold)
                    Spacer()
                    Button {
                        self.replyTo = nil
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .frame(width: 44, height: 44)
                    }
                    .accessibilityLabel(Text("you.comments.cancelReply"))
                }
                .font(.footnote)
                .foregroundStyle(.secondary)
            }
            HStack(alignment: .bottom, spacing: 8) {
                TextField("you.comments.placeholder", text: $draft, axis: .vertical)
                    .lineLimit(1...5)
                    .padding(.horizontal, FadioSpacing.m)
                    .padding(.vertical, 10)
                    .frame(minHeight: 44)
                    .background(Color.fadioSurface, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(Color.fadioLine, lineWidth: 1))
                    .focused($inputFocused)
                Button {
                    let text = draft
                    let parent = replyTo
                    Task {
                        if await model.send(text, replyingTo: parent, label: YouSyncLabel.comment) {
                            draft = ""
                            replyTo = nil
                        }
                    }
                } label: {
                    Image(systemName: "arrow.up.circle.fill")
                        .font(.title2)
                        .foregroundStyle(.fadioViolet)
                        .frame(width: 44, height: 44)
                }
                .disabled(draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                .accessibilityLabel(Text("you.comments.send"))
            }
        }
        .padding(.horizontal)
        .padding(.vertical, 8)
        .background(.bar)
    }
}

private struct CommentRow: View {
    let item: CommentItem
    /// La personne à qui ce commentaire répond.
    let parent: PersonRow?
    let isMine: Bool
    let react: (ReactionType?) -> Void
    let reply: () -> Void
    let edit: () -> Void
    let delete: () -> Void
    let report: () -> Void

    private var isReply: Bool { item.depth > 0 }

    var body: some View {
        VStack(alignment: .leading, spacing: FadioSpacing.xs) {
            HStack(spacing: FadioSpacing.s) {
                YouAvatar(person: item.author, size: isReply ? 32 : 40)
                VStack(alignment: .leading, spacing: 2) {
                    YouPersonName(person: item.author)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.fadioInk)
                    if isReply {
                        Text("social.comments.inReplyTo \(parentName)")
                            .font(.caption)
                            .foregroundStyle(.fadioInk2)
                    }
                    moment
                        .font(.caption)
                        .foregroundStyle(.fadioInk2)
                }
                .accessibilityElement(children: .combine)
                Spacer(minLength: 0)
                if !item.isPending { menu }
            }
            Text(verbatim: item.content)
                .foregroundStyle(.fadioInk)
                .fixedSize(horizontal: false, vertical: true)
            if !item.isPending {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: FadioSpacing.xs) { actions }
                    VStack(alignment: .leading, spacing: 0) { actions }
                }
            }
        }
        .opacity(item.isPending ? 0.6 : 1)
        .accessibilityElement(children: .contain)
    }

    private var parentName: Text {
        let name = parent?.title.map { Text(verbatim: $0) } ?? Text("you.person.unknown")
        return name.fontWeight(.bold).foregroundStyle(Color.fadioVioletText)
    }

    private var moment: some View {
        HStack(spacing: FadioSpacing.xxs) {
            if item.isPending {
                Image(systemName: "clock")
                    .accessibilityHidden(true)
                Text("you.comments.pending")
            } else {
                YouRelativeTime(date: item.createdAt)
            }
            if item.isEdited {
                Text(verbatim: "·")
                    .accessibilityHidden(true)
                Text("you.comments.edited")
            }
        }
    }

    @ViewBuilder
    private var actions: some View {
        SocialReactionBar(reactions: item.reactions, react: react)
        Button("you.comments.reply", action: reply)
            .buttonStyle(.fadioPillQuiet)
    }

    private var menu: some View {
        Menu {
            if isMine {
                Button("you.comments.edit", systemImage: "pencil", action: edit)
                Button("you.comments.delete", systemImage: "trash", role: .destructive, action: delete)
            } else {
                Button("you.report.action", systemImage: "flag", action: report)
            }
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
