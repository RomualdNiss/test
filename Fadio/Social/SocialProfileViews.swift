import SwiftUI
import FadioFeatures

// Le profil social : le même pour mes amis et pour moi, et « Qui voit mon profil ».

/// La carte d'identité : photo, nom, pseudo, texte, puis séances, série et badges (ou pourquoi on ne les voit pas).
struct SocialProfileCard<Actions: View>: View {
    let profile: SocialProfileSnapshot
    @ViewBuilder var actions: () -> Actions
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        FadioCard(spacing: FadioSpacing.m) {
            VStack(spacing: FadioSpacing.xs) {
                YouAvatar(person: profile.person, size: 88)
                VStack(spacing: 2) {
                    YouPersonName(person: profile.person)
                        .font(.title2.bold())
                        .foregroundStyle(.fadioInk)
                    if let username = profile.person?.username {
                        Text(verbatim: "@" + username)
                            .font(.subheadline)
                            .foregroundStyle(.fadioInk2)
                    }
                }
                .accessibilityElement(children: .combine)
                if let bio = profile.bio {
                    Text(verbatim: bio)
                        .font(.body)
                        .foregroundStyle(.fadioInk)
                }
            }
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity)
            if profile.showsDetails {
                stats
            } else {
                HStack(alignment: .firstTextBaseline, spacing: FadioSpacing.xs) {
                    Image(systemName: "lock.fill")
                        .accessibilityHidden(true)
                    Text(lockedText)
                }
                .font(.subheadline)
                .foregroundStyle(.fadioInk2)
                .frame(maxWidth: .infinity)
            }
            actions()
        }
    }

    private var lockedText: LocalizedStringKey {
        switch profile.visibility {
        case .private: return "social.profile.locked.private"
        case .friends, .public: return "social.profile.locked.friends"
        }
    }

    private var stats: some View {
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(spacing: FadioSpacing.xs))
            : AnyLayout(HStackLayout(spacing: FadioSpacing.xs))
        return layout {
            if let count = profile.workouts {
                stat(Text(count, format: .number), label: "you.profile.workouts")
            }
            if let days = profile.streakDays {
                stat(Text("you.days \(days)"), label: "social.profile.streak")
            }
            if let count = profile.badgeCount {
                stat(Text(count, format: .number), label: "you.badges.title")
            }
        }
    }

    private func stat(_ value: Text, label: LocalizedStringKey) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            value
                .font(.headline.weight(.heavy).monospacedDigit())
                .foregroundStyle(.fadioInk)
            Text(label)
                .font(.caption)
                .foregroundStyle(.fadioInk2)
        }
        .lineLimit(1)
        .minimumScaleFactor(0.8)
        .padding(.horizontal, FadioSpacing.s)
        .padding(.vertical, FadioSpacing.xs)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.fadioSurface2, in: RoundedRectangle(cornerRadius: FadioRadius.control, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}

/// Le profil d'une personne, ou le mien.
struct YouFriendProfileView: View {
    let userID: String
    @Environment(\.fadioContext) private var context
    @Environment(AppModel.self) private var app

    var body: some View {
        SocialProfileContent(model: FriendProfileModel(userID: userID, context: context, currentUserID: app.profile?.id))
    }
}

private struct SocialProfileContent: View {
    @State private var model: FriendProfileModel
    @State private var confirmRemove = false
    @State private var confirmBlock = false
    @State private var showReport = false
    @Environment(AppModel.self) private var app
    @Environment(AppRouter.self) private var router

    /// Les badges montrés avant « +6 ».
    private static let shownBadges = 4

    init(model: FriendProfileModel) {
        _model = State(wrappedValue: model)
    }

    var body: some View {
        YouLoadableContent(state: model.summary, isEmpty: { _ in false }, retry: { await model.load() }) {
            EmptyView()
        } content: { summary, stale in
            let profile = SocialProfileSnapshot(summary)
            ScrollView {
                VStack(alignment: .leading, spacing: FadioSpacing.m) {
                    if stale { YouStaleNote() }
                    SocialProfileCard(profile: profile) { relationActions }
                    if !profile.badges.isEmpty { badges(profile) }
                    posts
                }
                .padding(FadioSpacing.m)
            }
            .background(.fadioBackground)
        }
        .navigationTitle(Text(verbatim: model.snapshot?.person?.title ?? ""))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if model.relation != .me, model.summary.value != nil {
                ToolbarItem(placement: .primaryAction) { moreMenu }
            }
        }
        .task(id: app.syncGeneration) { await model.load() }
        .youWriteErrorAlert($model.writeError)
        .confirmationDialog("you.friends.remove.confirm", isPresented: $confirmRemove, titleVisibility: .visible) {
            Button("you.friends.remove", role: .destructive) { Task { await model.remove(label: YouSyncLabel.friend) } }
            Button("action.cancel", role: .cancel) {}
        }
        .confirmationDialog("you.friends.block.confirm", isPresented: $confirmBlock, titleVisibility: .visible) {
            Button("you.friends.block", role: .destructive) { Task { await model.block(label: YouSyncLabel.friend) } }
            Button("action.cancel", role: .cancel) {}
        } message: {
            Text("you.friends.block.message")
        }
        .youReportDialog(isPresented: $showReport) { reason in
            Task { await model.report(reason, label: YouSyncLabel.report) }
        }
    }

    private var moreMenu: some View {
        Menu {
            if model.relation == .friend {
                Button("you.friends.remove", systemImage: "person.badge.minus", role: .destructive) { confirmRemove = true }
            }
            if model.relation != .blocked {
                Button("you.friends.block", systemImage: "hand.raised") { confirmBlock = true }
            }
            Button("you.report.action", systemImage: "flag") { showReport = true }
        } label: {
            Image(systemName: "ellipsis")
        }
        .accessibilityLabel(Text("you.post.more"))
    }

    // MARK: Ce que je peux faire

    @ViewBuilder
    private var relationActions: some View {
        switch model.relation {
        case .me?:
            pair {
                Button { router.present(.settings(.profile)) } label: { wide("social.profile.edit") }
                    .buttonStyle(.fadioSecondaryWide)
                Button { router.present(.social(.privacy)) } label: { wide("social.privacy.title") }
                    .buttonStyle(.fadioSecondaryWide)
            }
        case .friend?:
            pair {
                Button { confirmRemove = true } label: { wide("social.relation.friends") }
                    .buttonStyle(.fadioSecondaryWide)
                    .accessibilityHint(Text("you.friends.remove"))
                Button("social.profile.challenge") { router.present(.social(.challengeFriend(userId: model.userID))) }
                    .buttonStyle(.fadioPrimary)
            }
        case .requestSent?:
            Text("you.friends.relation.sent")
                .fadioPill(.quiet)
                .frame(maxWidth: .infinity)
        case .requestReceived?:
            Button("you.friends.accept") {
                Haptics.success()
                Task { await model.accept(label: YouSyncLabel.friend) }
            }
            .buttonStyle(.fadioPrimary)
        case .stranger?:
            Button("you.friends.add") {
                Haptics.success()
                Task { await model.invite(label: YouSyncLabel.friend) }
            }
            .buttonStyle(.fadioPrimary)
            .disabled(model.snapshot?.person?.username == nil)
        case .blocked?, nil:
            EmptyView()
        }
    }

    /// Deux boutons de même hauteur côte à côte, l'un sous l'autre si le texte est grand.
    private func pair<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        let buttons = content()
        return ViewThatFits(in: .horizontal) {
            HStack(spacing: FadioSpacing.xs) { buttons }
            VStack(spacing: FadioSpacing.xs) { buttons }
        }
    }

    private func wide(_ title: LocalizedStringKey) -> some View {
        Text(title)
            .lineLimit(1)
            .frame(minHeight: 52)
    }

    // MARK: Badges

    private func badges(_ profile: SocialProfileSnapshot) -> some View {
        let hidden = profile.hiddenBadges(shown: Self.shownBadges)
        return VStack(alignment: .leading, spacing: FadioSpacing.xs) {
            SocialPeopleTitle(title: Text(model.relation == .me ? LocalizedStringKey("social.profile.badges.mine") : LocalizedStringKey("social.profile.badges")))
            FadioCard {
                HStack(spacing: FadioSpacing.s) {
                    ForEach(profile.badges.prefix(Self.shownBadges)) { badge in
                        BadgeMedal(art: badge.art, tier: badge.tierValue, size: 46)
                            .accessibilityElement(children: .ignore)
                            .accessibilityLabel(Text(verbatim: badge.name ?? ""))
                    }
                    if hidden > 0 {
                        Text(verbatim: "+\(hidden)")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.fadioInk2)
                            .accessibilityLabel(Text("social.profile.badges.more \(hidden)"))
                    }
                    Spacer(minLength: 0)
                }
                .padding(.bottom, FadioSpacing.xxs)
            }
        }
    }

    // MARK: Publications

    private var posts: some View {
        let list = model.posts.value ?? []
        return VStack(alignment: .leading, spacing: FadioSpacing.xs) {
            SocialPeopleTitle(title: Text("social.profile.posts"))
            if list.isEmpty {
                FadioCard {
                    Text(model.posts.isLoading ? LocalizedStringKey("state.loading") : LocalizedStringKey("you.profile.noPosts"))
                        .foregroundStyle(.fadioInk2)
                }
            }
            LazyVStack(spacing: FadioSpacing.s) {
                ForEach(list) { post in
                    FadioCard {
                        YouRelativeTime(date: SocialTime.date(post.createdAt))
                            .font(.caption)
                            .foregroundStyle(.fadioInk2)
                        if let name = post.workout?.name, !name.isEmpty {
                            Text(verbatim: name)
                                .font(.title3.bold())
                                .foregroundStyle(.fadioInk)
                        }
                        if let content = post.content, !content.isEmpty {
                            Text(verbatim: content)
                                .foregroundStyle(.fadioInk)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        if let workout = post.workout {
                            SocialWorkoutCard(workout: workout, postID: post.id, showsTitle: false)
                        }
                        NavigationLink(value: YouSheet.comments(postId: post.id)) {
                            Text("you.post.comments \(post.commentCount ?? 0)")
                        }
                        .buttonStyle(.fadioPillQuiet)
                    }
                }
            }
        }
    }
}

/// « Mon profil » : qui le voit, et l'aperçu de ce que voit un ami ou n'importe qui.
struct SocialPrivacyView: View {
    @Environment(\.fadioContext) private var context
    @Environment(AppModel.self) private var app

    var body: some View {
        SocialPrivacyContent(model: ProfileVisibilityModel(userID: app.profile?.id, visibility: app.profile?.socialVisibilityValue,
                                                           context: context))
    }
}

private struct SocialPrivacyContent: View {
    @State private var model: ProfileVisibilityModel
    @State private var viewer: SocialViewer = .friend
    @Environment(AppModel.self) private var app
    @Environment(AppRouter.self) private var router

    private static let choices: [SocialVisibility] = [.public, .friends, .private]

    init(model: ProfileVisibilityModel) {
        _model = State(wrappedValue: model)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: FadioSpacing.m) {
                FadioCard(spacing: 0) {
                    ForEach(Self.choices, id: \.self) { choice in
                        if choice != Self.choices.first { Divider() }
                        row(choice)
                    }
                }
                VStack(alignment: .leading, spacing: FadioSpacing.xs) {
                    SocialPeopleTitle(title: Text("social.privacy.preview"))
                    Picker("social.privacy.preview", selection: $viewer) {
                        Text("social.privacy.preview.friend").tag(SocialViewer.friend)
                        Text("social.privacy.preview.public").tag(SocialViewer.everyone)
                    }
                    .pickerStyle(.segmented)
                    preview
                }
                Text("social.privacy.never")
                    .font(.subheadline)
                    .foregroundStyle(.fadioInk2)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity)
                Button("social.profile.edit") { router.present(.settings(.profile)) }
                    .buttonStyle(.fadioSecondaryWide)
            }
            .padding(FadioSpacing.m)
        }
        .background(.fadioBackground)
        .navigationTitle("social.privacy.title")
        .navigationBarTitleDisplayMode(.inline)
        .task(id: app.syncGeneration) { await model.load() }
        .youWriteErrorAlert($model.writeError)
    }

    @ViewBuilder
    private var preview: some View {
        if let profile = model.preview(as: viewer) {
            SocialProfileCard(profile: profile) { EmptyView() }
        } else if let error = model.summary.error {
            FadioCard {
                Text(verbatim: error.userMessage)
                    .foregroundStyle(.fadioInk2)
                Button("action.retry") { Task { await model.load() } }
                    .buttonStyle(.fadioSecondary)
            }
        } else {
            FadioCard {
                ProgressView()
                    .frame(maxWidth: .infinity, minHeight: 120)
                    .accessibilityLabel(Text("state.loading"))
            }
        }
    }

    private func row(_ choice: SocialVisibility) -> some View {
        let selected = model.visibility == choice
        return Button {
            Haptics.selection()
            Task {
                guard await model.choose(choice) else { return }
                await app.reloadProfile()
            }
        } label: {
            HStack(spacing: FadioSpacing.s) {
                FadioIconBadge(systemName: Self.symbol(choice), color: .fadioViolet, size: 40)
                VStack(alignment: .leading, spacing: 2) {
                    Text(Self.title(choice))
                        .font(.body.weight(.semibold))
                        .foregroundStyle(.fadioInk)
                    Text(Self.detail(choice))
                        .font(.subheadline)
                        .foregroundStyle(.fadioInk2)
                }
                .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                if selected {
                    Image(systemName: "checkmark")
                        .font(.body.weight(.bold))
                        .foregroundStyle(.fadioVioletText)
                        .accessibilityHidden(true)
                }
            }
            .padding(.vertical, FadioSpacing.xs)
            .frame(minHeight: 56)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(model.isSaving)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private static func title(_ choice: SocialVisibility) -> LocalizedStringKey {
        switch choice {
        case .public: return "social.privacy.public"
        case .friends: return "social.privacy.friends"
        case .private: return "social.privacy.private"
        }
    }

    private static func detail(_ choice: SocialVisibility) -> LocalizedStringKey {
        switch choice {
        case .public: return "social.privacy.public.detail"
        case .friends: return "social.privacy.friends.detail"
        case .private: return "social.privacy.private.detail"
        }
    }

    private static func symbol(_ choice: SocialVisibility) -> String {
        switch choice {
        case .public: return "globe"
        case .friends: return "person.2.fill"
        case .private: return "lock.fill"
        }
    }
}
