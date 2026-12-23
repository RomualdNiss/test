import SwiftUI
import Charts
import FadioFeatures

// Points d'entrée du domaine Toi (agent « You »). Contrat avec la coquille : ne pas renommer.

/// Le profil (refonte iOS 26) : poussé dans la pile d'Aujourd'hui depuis l'avatar, donc sans pile propre.
/// Identité sportive, tendances, badges, puis « Mon mois », « Mon plan » et « Connexions et données ».
struct YouScreen: View {
    @Environment(\.fadioContext) private var context

    var body: some View {
        YouHome(model: YouHomeModel(context: context), month: MonthGoalsModel(context: context), context: context)
    }
}

/// Une feuille du domaine Toi (ouverte par le routeur), avec sa propre pile de navigation.
struct YouSheetView: View {
    let route: YouSheet
    @Environment(\.dismiss) private var dismiss
    @State private var path = NavigationPath()

    var body: some View {
        NavigationStack(path: $path) {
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
        .environment(\.openYouRoute, OpenYouRoute { path.append($0) })
    }
}

/// Empile une route dans la pile qui porte la vue (profil ou feuille), pour un appui qui fait aussi autre chose
/// (marquer une notification lue) : un geste posé sur un `NavigationLink` de liste l'empêche de s'ouvrir.
struct OpenYouRoute {
    var push: @MainActor (YouSheet) -> Void

    @MainActor
    func callAsFunction(_ route: YouSheet) { push(route) }
}

private struct OpenYouRouteKey: EnvironmentKey {
    static let defaultValue: OpenYouRoute? = nil
}

extension EnvironmentValues {
    var openYouRoute: OpenYouRoute? {
        get { self[OpenYouRouteKey.self] }
        set { self[OpenYouRouteKey.self] = newValue }
    }
}

/// Le contenu d'une route, poussable dans n'importe quelle pile (profil, feuille, notifications).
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
        case .leaderboard: SocialLeaderboardScreen()
        case .weightHistory: YouWeightHistoryView()
        case .recap: YouRecapView()
        case .monthGoals: YouMonthGoalsView()
        case .weeklyCoach: YouWeeklyCoachView()
        case .journal: YouJournalView()
        case .connections: YouConnectionsView()
        }
    }
}

struct YouDomain: ViewModifier {
    func body(content: Content) -> some View { content }
}

private struct YouHome: View {
    @State private var model: YouHomeModel
    @State private var month: MonthGoalsModel
    @State private var device: DeviceProfileModel?
    let context: FadioContext
    @Environment(AppModel.self) private var app
    @Environment(AppRouter.self) private var router

    init(model: YouHomeModel, month: MonthGoalsModel, context: FadioContext) {
        _model = State(wrappedValue: model)
        _month = State(wrappedValue: month)
        self.context = context
    }

    var body: some View {
        Group {
            if let error = model.firstError {
                ErrorStateView(message: error.userMessage) { await load() }
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: FadioSpacing.l) {
                        if model.isStale { YouStaleNote() }
                        YouIdentityHeader(person: me, model: model)
                            .fadioSkeleton(isFirstLoad)
                        YouWeightCard(model: model, context: context)
                        YouStreakCard(model: model, context: context)
                        YouBodyCard(model: model, context: context)
                        YouWorkoutsCard(model: model, context: context)
                        badgesSection
                        monthSection
                        planSection
                        connectionsSection
                    }
                    .padding(.horizontal, FadioSpacing.m)
                    .padding(.bottom, FadioSpacing.xxl)
                }
                .refreshable { await load() }
            }
        }
        .background(Color.fadioBackground.ignoresSafeArea())
        .navigationTitle("you.screen.title")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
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
        .task(id: app.syncGeneration) { await load() }
        .onAppear {
            // Réglages gardés sur cet iPhone (mode vacances) : relus à chaque retour sur le profil.
            device = DeviceProfileModel(store: UserDefaultsDeviceProfileStore(userID: app.userID))
        }
        .onChange(of: router.sheet == nil) { _, closed in
            // Une feuille Réglages (cycle, vacances…) se ferme : on relit ce qui est gardé sur l'iPhone.
            if closed { device = DeviceProfileModel(store: UserDefaultsDeviceProfileStore(userID: app.userID)) }
        }
    }

    private func load() async {
        async let home: Void = model.load()
        async let goals: Void = month.load()
        _ = await (home, goals)
    }

    private var isFirstLoad: Bool {
        model.profile.value == nil && model.gamification.value == nil && model.profile.isLoading
    }

    private var bellSymbol: String {
        model.unreadNotifications > 0 ? "bell.badge" : "bell"
    }

    private var unreadText: Text {
        let count = model.unreadNotifications
        if count >= YouHomeModel.unreadCap { return Text("you.notifications.unread.many \(YouHomeModel.unreadCap)") }
        return Text("you.notifications.unread.count \(count)")
    }

    private var me: PersonRow? {
        if let profile = model.profile.value {
            return PersonRow(id: profile.id, name: [profile.displayName, profile.firstName].compactMap { $0 }.first { !$0.isEmpty },
                             username: profile.username,
                             avatarURL: AvatarLink.url(profile.avatarUrl))
        }
        return app.youMe
    }

    // MARK: Badges

    private var badgesSection: some View {
        VStack(alignment: .leading, spacing: FadioSpacing.s) {
            FadioSectionHeader("you.badges.title") {
                NavigationLink(value: YouSheet.badges) {
                    Text("you.home.seeAll")
                        .foregroundStyle(Color.fadioVioletText)
                        .frame(minHeight: 44)
                }
            }
            NavigationLink(value: YouSheet.badges) {
                FadioCard {
                    let unlocks = model.recentUnlocks
                    if unlocks.isEmpty {
                        Text("you.badges.recent.none")
                            .font(.subheadline)
                            .foregroundStyle(Color.fadioInk2)
                    } else {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(alignment: .top, spacing: FadioSpacing.s) {
                                ForEach(unlocks) { group in
                                    let unlock = group.unlock
                                    VStack(spacing: FadioSpacing.xxs) {
                                        YouBadgeIcon(icon: unlock.badge?.icon, unlocked: true, symbol: unlock.symbol)
                                            .overlay(alignment: .topTrailing) {
                                                if group.count > 1 {
                                                    Text("you.badges.times \(group.count)")
                                                        .font(.caption2.weight(.heavy).monospacedDigit())
                                                        .foregroundStyle(Color.white)
                                                        .padding(.horizontal, 5)
                                                        .padding(.vertical, 2)
                                                        .background(Color.fadioViolet, in: Capsule())
                                                        .fixedSize()
                                                        .offset(x: 12, y: -4)
                                                }
                                            }
                                        Text(verbatim: unlock.displayTitle)
                                            .font(.caption.weight(.semibold))
                                            .foregroundStyle(Color.fadioInk)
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
    }

    // MARK: Mon mois

    private var monthSection: some View {
        VStack(alignment: .leading, spacing: FadioSpacing.s) {
            FadioSectionHeader("you.section.month")
            YouRowGroup {
                NavigationLink(value: YouSheet.recap) {
                    YouRow(title: "recap.title", subtitle: Text("recap.subtitle"), symbol: "chart.bar.xaxis", color: .fadioViolet)
                }
                .accessibilityIdentifier("you.profile.recap")
                NavigationLink(value: YouSheet.monthGoals) {
                    YouRow(title: "you.month.goals", subtitle: monthSubtitle, symbol: "target", color: .fadioViolet)
                }
                NavigationLink(value: YouSheet.objectives) {
                    YouRow(title: "you.month.objectives", subtitle: objectivesSubtitle, symbol: "trophy", color: .fadioAmber)
                }
                NavigationLink(value: YouSheet.leaderboard) {
                    YouRow(title: "you.leaderboard.title", subtitle: Text("you.leaderboard.teaser"), symbol: "list.number", color: .fadioSky)
                }
                NavigationLink(value: YouSheet.weeklyCoach) {
                    YouRow(title: "you.coach.title", subtitle: Text("you.coach.subtitle"), symbol: "text.bubble", color: .fadioViolet)
                }
                Button {
                    router.present(.today(.insight(periodStart: nil)))
                } label: {
                    YouRow(title: "you.month.reports", subtitle: Text("you.month.reports.subtitle"), symbol: "chart.bar", color: .fadioCoral)
                }
                NavigationLink(value: YouSheet.journal) {
                    YouRow(title: "you.journal.title", subtitle: Text("you.journal.subtitle"), symbol: "calendar", color: .fadioSky)
                }
            }
            .buttonStyle(.plain)
        }
    }

    private var monthSubtitle: Text {
        let summary = month.summary
        if summary.total == 0 { return Text("you.month.goals.none") }
        return Text("you.month.goals.onTrack \(summary.onTrack) \(summary.total)")
    }

    private var objectivesSubtitle: Text {
        let active = model.activeObjectives.count
        if active == 0 { return Text("you.objectives.none") }
        return Text("you.month.objectives.active \(active)")
    }

    // MARK: Mon plan

    private var planSection: some View {
        VStack(alignment: .leading, spacing: FadioSpacing.s) {
            FadioSectionHeader("you.section.plan")
            YouRowGroup {
                Button {
                    router.present(.settings(.goalPlan))
                } label: {
                    YouRow(title: "settings.goalPlan.title", subtitle: Text("you.plan.goal.subtitle"), symbol: "scope", color: .fadioViolet)
                }
                NavigationLink(value: YouSheet.weeklyCoach) {
                    YouRow(title: "you.plan.coach", subtitle: Text("you.plan.coach.subtitle"), symbol: "sparkles", color: .fadioViolet)
                }
                Button {
                    router.present(.settings(.reminders))
                } label: {
                    YouRow(title: "settings.reminders.title", subtitle: Text("settings.reminders.subtitle"), symbol: "bell", color: .fadioAmber)
                }
                Button {
                    router.present(.settings(.cycle))
                } label: {
                    YouRow(title: "settings.cycle.title", subtitle: Text("settings.cycle.subtitle"), symbol: "heart", color: .fadioCoral)
                }
                Button {
                    router.present(.settings(.vacation))
                } label: {
                    YouRow(title: "settings.vacation.title", subtitle: vacationSubtitle, symbol: "beach.umbrella", color: .fadioSky)
                }
                Button {
                    router.present(.settings(.profile))
                } label: {
                    YouRow(title: "settings.profile.title", subtitle: Text("you.plan.profile.subtitle"), symbol: "person", color: .fadioViolet)
                }
            }
            .buttonStyle(.plain)
        }
    }

    private var vacationSubtitle: Text {
        guard let device else { return Text("settings.vacation.subtitle") }
        switch device.vacationState(today: context.today) {
        case .active: return Text("settings.vacation.state.active")
        case .scheduled: return Text("settings.vacation.state.scheduled")
        case .off, .past: return Text("settings.vacation.subtitle")
        }
    }

    // MARK: Connexions et données

    private var connectionsSection: some View {
        VStack(alignment: .leading, spacing: FadioSpacing.s) {
            FadioSectionHeader("you.section.data")
            YouRowGroup {
                NavigationLink(value: YouSheet.connections) {
                    YouRow(title: "you.connections.title", subtitle: Text("you.connections.subtitle"), symbol: "link", color: .fadioViolet)
                }
                // Test UI : l'appui doit pousser l'écran Connexions (il ne le faisait pas).
                .accessibilityIdentifier("you.profile.connections")
                Button {
                    router.present(.today(.dataQuality))
                } label: {
                    YouRow(title: "you.data.quality", subtitle: Text("you.data.quality.subtitle"), symbol: "checkmark.shield", color: .fadioSuccess)
                }
                Button {
                    router.present(.settings(.data))
                } label: {
                    YouRow(title: "settings.data.title", subtitle: Text("you.data.mine.subtitle"), symbol: "externaldrive", color: .fadioSky)
                }
                NavigationLink(value: YouSheet.friends) {
                    YouRow(title: "you.friends.title", subtitle: friendsSubtitle, symbol: "person.2", color: .fadioCoral)
                }
                Button {
                    router.present(.settings(.settings))
                } label: {
                    YouRow(title: "settings.title", subtitle: Text("you.data.settings.subtitle"), symbol: "gearshape", color: .fadioInk2)
                }
            }
            .buttonStyle(.plain)
        }
    }

    private var friendsSubtitle: Text {
        let count = model.friends.value?.count ?? 0
        if count == 0 { return Text("you.friends.none") }
        return Text("you.friends.count \(count)")
    }
}

/// Une carte du profil : titre avec pastille, chevron, contenu. (Signature gardée depuis l'onglet Toi.)
struct YouCard<Content: View>: View {
    let title: LocalizedStringKey
    let symbol: String
    @ViewBuilder let content: () -> Content

    var body: some View {
        FadioCard {
            HStack(spacing: FadioSpacing.xs) {
                FadioIconBadge(systemName: symbol, color: .fadioViolet)
                Text(title)
                    .font(.headline)
                    .foregroundStyle(Color.fadioInk)
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.bold))
                    .foregroundStyle(Color.fadioInk3)
                    .accessibilityHidden(true)
            }
            content()
        }
        .contentShape(RoundedRectangle(cornerRadius: FadioRadius.card, style: .continuous))
    }
}

enum YouStreakText {
    static func name(_ key: String) -> LocalizedStringKey {
        switch key.lowercased() {
        case "logging", "log", "journal": return "you.streak.logging"
        case "workouts", "workout", "training": return "you.streak.workouts"
        case "hydration", "hydration_goal", "water": return "you.streak.hydration"
        case "steps", "steps_goal": return "you.streak.steps"
        case "protein": return "today.streaks.protein"
        case "nutrition_goal": return "today.streaks.nutrition"
        case "weight_log", "weight": return "today.streaks.weight"
        default: return "you.streak.other"
        }
    }
}
