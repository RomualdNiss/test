import SwiftUI
import Charts
import FadioFeatures

// Points d'entrée du domaine Toi (agent « You »). Contrat avec la coquille : ne pas renommer.

/// Onglet Toi : qui je suis, mes tendances, mes badges et objectifs, mes amis.
struct YouScreen: View {
    @Environment(\.fadioContext) private var context

    var body: some View {
        YouHome(model: YouHomeModel(context: context), context: context)
    }
}

/// Une feuille du domaine Toi (ouverte par le routeur), avec sa propre pile de navigation.
struct YouSheetView: View {
    let route: YouSheet
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            YouRouteContent(route: route)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("action.done") { dismiss() }
                    }
                }
                .navigationDestination(for: YouSheet.self) { next in
                    YouRouteContent(route: next)
                }
        }
    }
}

/// Le contenu d'une route, poussable dans n'importe quelle pile (onglet Toi, feuille, notifications).
struct YouRouteContent: View {
    let route: YouSheet

    var body: some View {
        switch route {
        case .comments(let postId): YouCommentsView(postID: postId)
        case .profile(let userId): YouFriendProfileView(userID: userId)
        case .shareWorkout(let sessionId): YouShareWorkoutView(sessionID: sessionId)
        case .notifications: YouNotificationsView()
        case .friends: YouFriendsView()
        case .badges: YouBadgesView()
        case .objectives: YouObjectivesView()
        case .leaderboard: YouLeaderboardView()
        case .weightHistory: YouWeightHistoryView()
        }
    }
}

struct YouDomain: ViewModifier {
    func body(content: Content) -> some View { content }
}

private struct YouHome: View {
    @State private var model: YouHomeModel
    let context: FadioContext
    @Environment(AppModel.self) private var app
    @Environment(AppRouter.self) private var router

    init(model: YouHomeModel, context: FadioContext) {
        _model = State(wrappedValue: model)
        self.context = context
    }

    var body: some View {
        Group {
            if let error = model.firstError {
                ErrorStateView(message: error.userMessage) { await model.load() }
            } else if model.profile.value == nil && model.gamification.value == nil && model.weight.value == nil {
                LoadingStateView()
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        if model.isStale { YouStaleNote() }
                        header
                        streaks
                        weightCard
                        workoutsCard
                        badgesCard
                        objectivesCard
                        friendsCard
                    }
                    .padding()
                }
                .refreshable { await model.load() }
            }
        }
        .background(Color("Background"))
        .navigationTitle("you.title")
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                NavigationLink(value: YouSheet.notifications) {
                    Image(systemName: bellSymbol)
                        .frame(width: 44, height: 44)
                }
                .accessibilityLabel(Text("you.notifications.title"))
                .accessibilityValue(unreadText)
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    router.present(.settings(.settings))
                } label: {
                    Image(systemName: "gearshape")
                        .frame(width: 44, height: 44)
                }
                .accessibilityLabel(Text("you.settings"))
            }
        }
        .navigationDestination(for: YouSheet.self) { route in
            YouRouteContent(route: route)
        }
        .task(id: app.syncGeneration) { await model.load() }
    }

    private var bellSymbol: String {
        model.unreadNotifications > 0 ? "bell.badge" : "bell"
    }

    private var unreadText: Text {
        let count = model.unreadNotifications
        if count >= YouHomeModel.unreadCap { return Text("you.notifications.unread.many \(YouHomeModel.unreadCap)") }
        return Text("you.notifications.unread.count \(count)")
    }

    // MARK: En-tête

    private var me: PersonRow? {
        if let profile = model.profile.value {
            return PersonRow(id: profile.id, name: profile.displayName ?? profile.firstName, username: profile.username,
                             avatarURL: profile.avatarUrl.flatMap(SafeURL.http))
        }
        return app.youMe
    }

    private var header: some View {
        HStack(alignment: .center, spacing: 14) {
            YouAvatar(person: me, size: 64)
            VStack(alignment: .leading, spacing: 6) {
                YouPersonName(person: me)
                    .font(.title2.weight(.bold))
                if let username = me?.username, me?.name != nil {
                    Text(verbatim: "@\(username)")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                if let summary = model.gamification.value {
                    levelView(summary)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private func levelView(_ summary: GamificationSummary) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                if let level = summary.level {
                    Text("you.level \(level)")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Color.accentColor)
                }
                if let xp = summary.xp {
                    Text("you.xp \(Format.whole(xp))")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            }
            if let progress = summary.levelProgress {
                ProgressView(value: progress)
                    .tint(Color.accentColor)
                    .accessibilityLabel(Text("you.level.progress"))
                    .accessibilityValue(Text(progress, format: .percent.precision(.fractionLength(0))))
            }
        }
    }

    @ViewBuilder
    private var streaks: some View {
        let active = (model.gamification.value?.streaks ?? []).filter { ($0.current ?? 0) > 0 }
        if !active.isEmpty {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(active, id: \.key) { streak in
                        HStack(spacing: 6) {
                            Image(systemName: "flame.fill")
                                .foregroundStyle(Color("Coral"))
                                .accessibilityHidden(true)
                            Text(YouStreakText.name(streak.key))
                            Text("you.days \(streak.current ?? 0)")
                                .fontWeight(.semibold)
                                .monospacedDigit()
                        }
                        .font(.footnote)
                        .padding(.horizontal, 12)
                        .frame(minHeight: 44)
                        .background(Color("Surface"), in: Capsule())
                        .accessibilityElement(children: .combine)
                    }
                }
            }
        }
    }

    // MARK: Tendances

    private var weightCard: some View {
        NavigationLink(value: YouSheet.weightHistory) {
            YouCard(title: "you.weight.title", symbol: "scalemass") {
                if let points = model.weight.value {
                    if let last = points.last {
                        HStack(alignment: .firstTextBaseline) {
                            Text(verbatim: Format.kg(last.kg))
                                .font(.title.weight(.bold).monospacedDigit())
                            Text(context.startOfDay(last.day), format: dayStyle)
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }
                        .accessibilityElement(children: .combine)
                        if points.count > 1 {
                            YouWeightChart(points: points, context: context)
                                .frame(height: 120)
                                .chartXAxis(.hidden)
                        }
                    } else {
                        Text("you.weight.empty.message")
                            .foregroundStyle(.secondary)
                    }
                } else if let error = model.weight.error {
                    Text(verbatim: error.userMessage).foregroundStyle(.secondary)
                } else {
                    ProgressView().accessibilityLabel(Text("state.loading"))
                }
            }
        }
        .buttonStyle(.plain)
    }

    private var workoutsCard: some View {
        Button {
            router.present(.workout(.history))
        } label: {
            YouCard(title: "you.workouts.title", symbol: "dumbbell") {
                switch model.weeklyWorkouts {
                case .failed(let error, .none):
                    Text(verbatim: error.userMessage).foregroundStyle(.secondary)
                default:
                    if let weeks = model.weeklyWorkouts.value {
                        let thisWeek = weeks.last?.count ?? 0
                        Text("you.workouts.thisWeek \(thisWeek)")
                            .font(.headline)
                        YouWeeklyWorkoutsChart(weeks: weeks, context: context)
                            .frame(height: 110)
                            .chartXAxis(.hidden)
                    } else {
                        ProgressView().accessibilityLabel(Text("state.loading"))
                    }
                }
            }
        }
        .buttonStyle(.plain)
    }

    // MARK: Badges, objectifs, amis

    private var badgesCard: some View {
        NavigationLink(value: YouSheet.badges) {
            YouCard(title: "you.badges.title", symbol: "rosette") {
                let unlocks = model.unlocks.value ?? []
                if unlocks.isEmpty {
                    Text("you.badges.recent.none")
                        .foregroundStyle(.secondary)
                } else {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 12) {
                            ForEach(unlocks) { unlock in
                                VStack(spacing: 4) {
                                    YouBadgeIcon(icon: unlock.badge?.icon, unlocked: true)
                                    Text(verbatim: unlock.badge?.name ?? unlock.badgeKey ?? "")
                                        .font(.caption)
                                        .lineLimit(2)
                                        .multilineTextAlignment(.center)
                                        .frame(width: 84)
                                }
                                .accessibilityElement(children: .combine)
                            }
                        }
                    }
                }
            }
        }
        .buttonStyle(.plain)
    }

    private var objectivesCard: some View {
        NavigationLink(value: YouSheet.objectives) {
            YouCard(title: "you.objectives.title", symbol: "target") {
                let active = model.activeObjectives
                if active.isEmpty {
                    Text("you.objectives.none")
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(active.prefix(3)) { objective in
                        YouObjectiveLine(title: objective.title, metric: objective.metric, period: objective.period,
                                      target: objective.target, current: objective.current, isPending: false)
                    }
                }
            }
        }
        .buttonStyle(.plain)
    }

    private var friendsCard: some View {
        VStack(spacing: 12) {
            NavigationLink(value: YouSheet.friends) {
                YouCard(title: "you.friends.title", symbol: "person.2") {
                    let friends = model.friends.value ?? []
                    if friends.isEmpty {
                        Text("you.friends.none")
                            .foregroundStyle(.secondary)
                    } else {
                        HStack(spacing: -8) {
                            ForEach(friends.prefix(6)) { friend in
                                YouAvatar(person: friend, size: 36)
                                    .overlay(Circle().stroke(Color("Surface"), lineWidth: 2))
                            }
                        }
                        Text("you.friends.count \(friends.count)")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .buttonStyle(.plain)
            NavigationLink(value: YouSheet.leaderboard) {
                YouCard(title: "you.leaderboard.title", symbol: "trophy") {
                    Text("you.leaderboard.teaser")
                        .foregroundStyle(.secondary)
                }
            }
            .buttonStyle(.plain)
        }
    }

    private var dayStyle: Date.FormatStyle {
        var style = Date.FormatStyle.dateTime.day().month(.abbreviated)
        style.timeZone = context.timeZone()
        return style
    }
}

/// Une carte de l'onglet Toi : titre, chevron, contenu.
struct YouCard<Content: View>: View {
    let title: LocalizedStringKey
    let symbol: String
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label(title, systemImage: symbol)
                    .font(.headline)
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.tertiary)
                    .accessibilityHidden(true)
            }
            content()
        }
        .padding()
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color("Surface"), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .contentShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
    }
}

enum YouStreakText {
    static func name(_ key: String) -> LocalizedStringKey {
        switch key.lowercased() {
        case "logging", "log", "journal": return "you.streak.logging"
        case "workouts", "workout", "training": return "you.streak.workouts"
        case "hydration", "water": return "you.streak.hydration"
        case "steps": return "you.streak.steps"
        default: return "you.streak.other"
        }
    }
}
