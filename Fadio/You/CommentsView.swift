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
            YouEmptyView(title: "you.comments.empty.title", message: "you.comments.empty.message", symbol: "bubble.left.and.bubble.right")
        } content: { items, stale in
            List {
                if stale { YouStaleNote() }
                ForEach(items) { item in
                    CommentRow(item: item, isMine: model.isMine(item)) { target in
                        Task {
                            for type in item.reactions.toggles(toReach: target) {
                                await model.toggleReaction(type, on: item, label: YouSyncLabel.reaction)
                            }
                        }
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
            }
            .listStyle(.plain)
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
                    .textFieldStyle(.roundedBorder)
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
    let isMine: Bool
    let react: (ReactionType?) -> Void
    let reply: () -> Void
    let edit: () -> Void
    let delete: () -> Void
    let report: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            YouAvatar(person: item.author, size: item.depth == 0 ? 32 : 26)
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    YouPersonName(person: item.author)
                        .font(.subheadline.weight(.semibold))
                    if item.isPending {
                        Label("you.comments.pending", systemImage: "clock")
                            .labelStyle(.iconOnly)
                            .foregroundStyle(.secondary)
                    } else {
                        YouRelativeTime(date: item.createdAt)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    if item.isEdited {
                        Text("you.comments.edited")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                Text(verbatim: item.content)
                    .fixedSize(horizontal: false, vertical: true)
                if !item.isPending {
                    HStack(spacing: 4) {
                        SocialReactionBar(reactions: item.reactions, react: react)
                        Button("you.comments.reply", action: reply)
                            .font(.footnote.weight(.semibold))
                            .frame(minHeight: 44)
                            .buttonStyle(.plain)
                    }
                }
            }
        }
        .padding(.leading, item.depth == 0 ? 0 : 32)
        .padding(.vertical, 4)
        .opacity(item.isPending ? 0.6 : 1)
        .accessibilityElement(children: .contain)
        .swipeActions(edge: .trailing) {
            if isMine && !item.isPending {
                Button("you.comments.delete", systemImage: "trash", role: .destructive, action: delete)
                Button("you.comments.edit", systemImage: "pencil", action: edit)
            } else if !item.isPending {
                Button("you.report.action", systemImage: "flag", action: report)
            }
        }
        .contextMenu {
            if !item.isPending {
                Button("you.comments.reply", systemImage: "arrowshape.turn.up.left", action: reply)
                if isMine {
                    Button("you.comments.edit", systemImage: "pencil", action: edit)
                    Button("you.comments.delete", systemImage: "trash", role: .destructive, action: delete)
                } else {
                    Button("you.report.action", systemImage: "flag", action: report)
                }
            }
        }
        .accessibilityActions {
            if !item.isPending {
                Button("you.comments.reply", action: reply)
                if isMine {
                    Button("you.comments.edit", action: edit)
                    Button("you.comments.delete", action: delete)
                } else {
                    Button("you.report.action", action: report)
                }
            }
        }
    }
}
