import SwiftUI
import FadioFeatures

/// Onglet Social : Fil / Défis / Classement, avec l'invitation, la confidentialité et les notifications en haut.
/// Contrat avec la coquille : `SocialScreen()` (ne pas renommer).
struct SocialScreen: View {
    @Environment(\.fadioContext) private var context
    @Environment(AppModel.self) private var app

    var body: some View {
        SocialHomeContent(
            feed: FeedModel(context: context, currentUserID: app.profile?.id),
            home: SocialHomeModel(context: context, currentUserID: app.profile?.id),
            challenges: SocialChallengesModel(context: context,
                                              book: SocialChallengeBook(store: UserDefaultsSocialChallengeStore(userID: app.userID))),
            leaderboard: SocialLeaderboardModel(context: context, currentUserID: app.profile?.id)
        )
    }
}

private struct SocialHomeContent: View {
    @State private var feed: FeedModel
    @State private var home: SocialHomeModel
    @State private var challenges: SocialChallengesModel
    @State private var leaderboard: SocialLeaderboardModel
    @State private var section: SocialSection = .feed
    /// La publication qu'un appui sur un ami vient d'amener à l'écran.
    @State private var highlightedID: String?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(AppModel.self) private var app
    @Environment(AppRouter.self) private var router

    init(feed: FeedModel, home: SocialHomeModel, challenges: SocialChallengesModel, leaderboard: SocialLeaderboardModel) {
        _feed = State(wrappedValue: feed)
        _home = State(wrappedValue: home)
        _challenges = State(wrappedValue: challenges)
        _leaderboard = State(wrappedValue: leaderboard)
    }

    var body: some View {
        ScrollViewReader { proxy in
            content { item in show(item, proxy) }
        }
    }

    /// Amène la publication sous les yeux et l'entoure un instant.
    private func show(_ item: FeedItem, _ proxy: ScrollViewProxy) {
        Haptics.selection()
        withAnimation(reduceMotion ? nil : FadioMotion.smooth) {
            highlightedID = item.id
            proxy.scrollTo(item.id, anchor: .top)
        }
        Task {
            try? await Task.sleep(for: .seconds(2))
            guard highlightedID == item.id else { return }
            withAnimation(reduceMotion ? nil : FadioMotion.smooth) { highlightedID = nil }
        }
    }

    private func content(show: @escaping (FeedItem) -> Void) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: FadioSpacing.m) {
                subtitle
                Picker("social.section", selection: $section) {
                    ForEach(SocialSection.allCases, id: \.self) { section in
                        Text(SocialHomeText.section(section)).tag(section)
                    }
                }
                .pickerStyle(.segmented)
                .onChange(of: section) { Haptics.selection() }
                switch section {
                case .feed:
                    SocialFeedSection(feed: feed, home: home, highlightedID: highlightedID, show: show)
                case .challenges:
                    SocialChallengesSection(model: challenges, friends: home.friendList)
                case .leaderboard:
                    SocialLeaderboardSection(model: leaderboard)
                }
            }
            .padding(.horizontal, FadioSpacing.m)
            .padding(.bottom, FadioSpacing.xxl)
        }
        .background(.fadioBackground)
        .refreshable { await reload() }
        .navigationTitle(Text("tab.social"))
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button {
                    router.present(.social(.invite))
                } label: {
                    Image(systemName: "person.badge.plus")
                }
                .accessibilityLabel(Text("social.invite.title"))
            }
            ToolbarItem(placement: .primaryAction) {
                Button {
                    router.present(.social(.privacy))
                } label: {
                    Image(systemName: "lock")
                }
                .accessibilityLabel(Text("social.privacy.title"))
            }
            ToolbarItem(placement: .primaryAction) {
                Button {
                    router.present(.you(.notifications))
                } label: {
                    Image(systemName: bellIcon)
                }
                .accessibilityLabel(Text("social.notifications"))
                .accessibilityValue(unreadText)
            }
        }
        .task(id: app.syncGeneration) { await reload() }
        .onChange(of: router.sheet) { _, newValue in
            // Une feuille fermée (notifications lues, défi créé, ami ajouté) : l'onglet se remet à jour.
            if newValue == nil { Task { await refreshAfterSheet() } }
        }
        .youWriteErrorAlert($feed.writeError)
        .youWriteErrorAlert($challenges.writeError)
    }

    private func reload() async {
        await feed.load()
        await home.load()
        await challenges.load(label: YouSyncLabel.challenge)
        await leaderboard.load()
    }

    private func refreshAfterSheet() async {
        await home.load()
        await challenges.load(label: YouSyncLabel.challenge)
    }

    private var bellIcon: String {
        home.unreadCount > 0 ? "bell.badge" : "bell"
    }

    private var unreadText: Text {
        let count = home.unreadCount
        if count > SocialHomeModel.unreadCap { return Text("you.notifications.unread.many \(SocialHomeModel.unreadCap)") }
        return Text("you.notifications.unread.count \(count)")
    }

    @ViewBuilder
    private var subtitle: some View {
        let friends = home.friendList.count
        if friends > 0 {
            let active = home.activeToday(feed: feed.items).count
            HStack(spacing: FadioSpacing.xxs) {
                Text("social.header.friends \(friends)")
                if active > 0 {
                    Text(verbatim: "·")
                        .accessibilityHidden(true)
                    Text("social.header.active \(active)")
                }
            }
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(.fadioInk2)
            .accessibilityElement(children: .combine)
        }
    }
}

enum SocialHomeText {
    static func section(_ section: SocialSection) -> LocalizedStringKey {
        switch section {
        case .feed: return "social.section.feed"
        case .challenges: return "social.section.challenges"
        case .leaderboard: return "social.section.leaderboard"
        }
    }
}

// MARK: Fil

private struct SocialFeedSection: View {
    let feed: FeedModel
    let home: SocialHomeModel
    let highlightedID: String?
    let show: (FeedItem) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: FadioSpacing.s) {
            SocialFriendsStrip(friends: home.friendList, active: home.activeToday(feed: feed.items),
                               todayItem: { home.todayItem(of: $0, feed: feed.items) }, show: show)
            SocialComposerCard()
            if let session = home.shareCandidate(feed: feed.items) {
                SocialSharePromptCard(session: session)
            }
            if feed.state.isStale { YouStaleNote() }
            switch feed.state {
            case .idle, .loading(.none):
                SocialPostSkeleton()
                    .accessibilityElement()
                    .accessibilityLabel(Text("state.loading"))
                SocialPostSkeleton()
                    .accessibilityHidden(true)
            case .failed(let error, .none):
                FadioCard {
                    Text(verbatim: error.userMessage)
                        .foregroundStyle(.fadioInk2)
                    Button("action.retry") { Task { await feed.load() } }
                        .buttonStyle(.fadioSecondary)
                }
            default:
                if feed.items.isEmpty {
                    SocialEmptyFeed()
                } else {
                    // De l'air entre les publications : chaque carte se lit comme un bloc à part.
                    LazyVStack(spacing: FadioSpacing.l) {
                        ForEach(feed.items) { item in
                            SocialPostCard(item: item, model: feed)
                                .overlay {
                                    if item.id == highlightedID {
                                        RoundedRectangle(cornerRadius: FadioRadius.card, style: .continuous)
                                            .strokeBorder(Color.fadioViolet, lineWidth: 2)
                                            .allowsHitTesting(false)
                                    }
                                }
                        }
                        if feed.canLoadMore {
                            ProgressView()
                                .frame(maxWidth: .infinity, minHeight: 44)
                                .accessibilityLabel(Text("state.loading"))
                                .task { await feed.loadMore() }
                        }
                    }
                }
            }
        }
    }
}

/// « Quoi de neuf ? » : écrire à ses amis, même sans avoir fait de séance.
private struct SocialComposerCard: View {
    @Environment(AppModel.self) private var app
    @Environment(AppRouter.self) private var router

    var body: some View {
        Button {
            router.present(.social(.newPost))
        } label: {
            FadioCard(padding: FadioSpacing.s) {
                HStack(spacing: FadioSpacing.s) {
                    YouAvatar(person: app.youMe, size: 40)
                        .accessibilityHidden(true)
                    Text("social.post.placeholder")
                        .foregroundStyle(.fadioInk2)
                    Spacer(minLength: 0)
                }
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text("social.post.new"))
        .accessibilityIdentifier("social.composer")
    }
}

/// Les amis en ronds : ajouter, puis chaque ami. Anneau violet : il a publié aujourd'hui, un appui montre sa
/// publication ; sinon l'appui ouvre son profil. Ceux qui ont publié d'abord, tous les amis au bout.
private struct SocialFriendsStrip: View {
    let friends: [PersonRow]
    let active: Set<String>
    let todayItem: (PersonRow) -> FeedItem?
    let show: (FeedItem) -> Void
    @Environment(AppRouter.self) private var router
    @ScaledMetric private var side: CGFloat = 56

    private var ordered: [PersonRow] {
        let first = friends.filter { active.contains($0.id) }
        return first + friends.filter { !active.contains($0.id) }
    }

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(alignment: .top, spacing: FadioSpacing.s) {
                Button {
                    router.present(.social(.invite))
                } label: {
                    bubble(title: "social.invite.short") {
                        Image(systemName: "plus")
                            .font(.title3.weight(.bold))
                            .foregroundStyle(.fadioVioletText)
                            .frame(width: side, height: side)
                            .background(Color.fadioViolet.opacity(0.14), in: Circle())
                    }
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text("social.invite.title"))

                ForEach(ordered) { friend in
                    let isActive = active.contains(friend.id)
                    Button {
                        if let item = todayItem(friend) {
                            show(item)
                        } else {
                            router.present(.you(.profile(userId: friend.id)))
                        }
                    } label: {
                        VStack(spacing: FadioSpacing.xxs) {
                            YouAvatar(person: friend, size: 56)
                                .padding(3)
                                .overlay(Circle().stroke(isActive ? Color.fadioViolet : Color.fadioLine, lineWidth: isActive ? 3 : 1.5))
                            YouPersonName(person: PersonRow(id: friend.id, name: friend.name?.split(separator: " ").first.map(String.init),
                                                            username: friend.username))
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.fadioInk)
                                .lineLimit(1)
                                .frame(maxWidth: 72)
                        }
                        .frame(minWidth: 44, minHeight: 44)
                    }
                    .buttonStyle(.plain)
                    .accessibilityElement(children: .combine)
                    .accessibilityValue(isActive ? Text("social.friend.activeToday") : Text(verbatim: ""))
                    .accessibilityHint(isActive ? Text("social.friend.showPost") : Text("you.post.authorHint"))
                }

                Button {
                    router.present(.you(.friends))
                } label: {
                    bubble(title: "social.friends") {
                        Image(systemName: "person.2")
                            .font(.title3.weight(.bold))
                            .foregroundStyle(.fadioInk2)
                            .frame(width: side, height: side)
                            .background(Color.fadioSurface2, in: Circle())
                    }
                }
                .buttonStyle(.plain)
            }
            .padding(.vertical, FadioSpacing.xxs)
        }
    }

    private func bubble<Icon: View>(title: LocalizedStringKey, @ViewBuilder icon: () -> Icon) -> some View {
        VStack(spacing: FadioSpacing.xxs) {
            icon()
                .padding(3)
            Text(title)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.fadioInk)
                .lineLimit(1)
        }
        .frame(minWidth: 44, minHeight: 44)
    }
}

/// « Ta séance d'hier : partager ? » (ouvre l'écran de partage existant).
private struct SocialSharePromptCard: View {
    let session: WorkoutSession
    @Environment(AppRouter.self) private var router

    var body: some View {
        FadioCard(style: .tinted(.fadioViolet)) {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: FadioSpacing.s) {
                    FadioIconBadge(systemName: "square.and.arrow.up", color: .fadioViolet, size: 40)
                    texts
                    Spacer(minLength: FadioSpacing.xs)
                    shareButton
                }
                VStack(alignment: .leading, spacing: FadioSpacing.s) {
                    texts
                    shareButton
                }
            }
        }
    }

    private var texts: some View {
        VStack(alignment: .leading, spacing: 2) {
            if let name = session.name, !name.isEmpty {
                Text("social.share.prompt.title \(name)")
                    .font(.headline)
                    .foregroundStyle(.fadioInk)
            } else {
                Text("social.share.prompt.untitled")
                    .font(.headline)
                    .foregroundStyle(.fadioInk)
            }
            Text("social.share.prompt.message")
                .font(.subheadline)
                .foregroundStyle(.fadioInk2)
        }
        .accessibilityElement(children: .combine)
    }

    private var shareButton: some View {
        Button("social.share.prompt.action") {
            router.present(.you(.shareWorkout(sessionId: session.id)))
        }
        .buttonStyle(.fadioSecondary)
    }
}

private struct SocialEmptyFeed: View {
    @Environment(AppRouter.self) private var router

    var body: some View {
        FadioEmptyCard(pose: .thumbs, title: "social.feed.empty.title", message: "you.feed.empty") {
            Button("social.invite.title") { router.present(.social(.invite)) }
                .buttonStyle(.fadioPrimary)
            Button("you.feed.findFriends") { router.present(.you(.friends)) }
                .buttonStyle(.fadioSecondary)
        }
    }
}
