import SwiftUI
import FadioFeatures

// Les défis entre amis : invitations, classement de chacun, création.

/// La partie « Défis » de l'onglet Social.
struct SocialChallengesSection: View {
    let model: SocialChallengesModel
    /// Mes amis, pour montrer la photo des participants.
    var friends: [PersonRow] = []
    @Environment(AppRouter.self) private var router

    var body: some View {
        VStack(alignment: .leading, spacing: FadioSpacing.s) {
            if model.isStale || model.sessions.isStale { YouStaleNote() }
            if let error = model.sessions.error, model.sessions.value == nil {
                FadioCard {
                    Text(verbatim: error.userMessage)
                        .foregroundStyle(.fadioInk2)
                    Button("action.retry") { Task { await model.load() } }
                        .buttonStyle(.fadioSecondary)
                }
            }
            let summaries = model.summaries
            if summaries.isEmpty {
                if model.isLoadingFirst {
                    SocialPostSkeleton()
                } else {
                    SocialChallengesEmpty()
                }
            } else {
                ForEach(summaries) { summary in
                    SocialChallengeCard(summary: summary, friends: friends) { accept in
                        Task { await model.answer(summary.challenge, accept: accept, label: YouSyncLabel.challenge) }
                    } remove: {
                        Task { await model.remove(summary.challenge, label: YouSyncLabel.challenge) }
                    }
                }
                Button {
                    router.present(.social(.newChallenge))
                } label: {
                    Label("social.challenge.create", systemImage: "plus")
                }
                .buttonStyle(.fadioSecondaryWide)
            }
            if !model.isLoadingFirst {
                Label(note, systemImage: noteSymbol)
                    .font(.footnote)
                    .foregroundStyle(.fadioInk2)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var noteSymbol: String {
        model.isShared ? "person.2.fill" : "iphone"
    }

    private var note: LocalizedStringKey {
        model.isShared ? "social.challenge.sharedNote" : "social.challenge.localNote"
    }
}

/// Un défi : période, objectif, progression (valeur écrite à côté de la jauge), classement des participants.
struct SocialChallengeCard: View {
    let summary: ChallengeSummary
    var friends: [PersonRow] = []
    /// Répondre à une invitation (vrai : rejoindre).
    let answer: (Bool) -> Void
    let remove: () -> Void
    @State private var confirmRemove = false
    @Environment(AppModel.self) private var app

    private var challenge: SocialChallenge { summary.challenge }
    /// Le défi d'un ami : on le quitte, on ne le supprime pas.
    private var isLeaving: Bool { challenge.share.map { !$0.isOwner } ?? false }
    private var removeTitle: LocalizedStringKey { isLeaving ? "social.challenge.leave" : "social.challenge.delete" }
    private var removeQuestion: LocalizedStringKey { isLeaving ? "social.challenge.leave.confirm" : "social.challenge.delete.confirm" }

    var body: some View {
        FadioCard(spacing: FadioSpacing.s) {
            HStack(alignment: .top, spacing: FadioSpacing.xs) {
                FadioIconBadge(systemName: SocialChallengeText.icon(challenge.metric), color: .fadioCoral, size: 28)
                VStack(alignment: .leading, spacing: 2) {
                    if summary.isInvitation {
                        Text("social.challenge.invitation \(inviter)")
                            .font(.subheadline.weight(.bold))
                            .foregroundStyle(.fadioVioletText)
                    }
                    Text(SocialChallengeText.period(challenge.period))
                        .font(.caption.weight(.bold))
                        .foregroundStyle(.fadioInk2)
                    Text(SocialChallengeText.goal(challenge.metric, target: Int(challenge.target.rounded())))
                        .font(.title3.weight(.heavy))
                        .foregroundStyle(.fadioInk)
                }
                Spacer(minLength: FadioSpacing.xs)
                if !summary.isInvitation {
                    Menu {
                        Button(removeTitle, systemImage: removeSymbol, role: .destructive) { confirmRemove = true }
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
            HStack(spacing: FadioSpacing.xs) {
                if challenge.share == nil {
                    SocialTag(title: "social.challenge.local")
                }
                status
            }
            ForEach(summary.standings) { standing in
                standingRow(standing)
            }
            if let people {
                people
                    .font(.caption)
                    .foregroundStyle(.fadioInk2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if summary.isInvitation { invitation }
        }
        .confirmationDialog(removeQuestion, isPresented: $confirmRemove, titleVisibility: .visible) {
            Button(removeTitle, role: .destructive) { remove() }
            Button("action.cancel", role: .cancel) {}
        }
    }

    private var removeSymbol: String { isLeaving ? "rectangle.portrait.and.arrow.right" : "trash" }

    private var inviter: String { challenge.share?.ownerName ?? String(localized: "you.person.unknown") }

    /// Qui participe déjà (invitation), qui n'a pas répondu, ou qui sera invité quand le défi partira.
    private var people: Text? {
        if summary.isInvitation { return Text("social.challenge.joined \(summary.joinedCount)") }
        if challenge.share == nil {
            return challenge.invitedFriendIDs.isEmpty ? nil : Text("social.challenge.toInvite \(challenge.invitedFriendIDs.count)")
        }
        return summary.waitingCount > 0 ? Text("social.challenge.waiting \(summary.waitingCount)") : nil
    }

    private var invitation: some View {
        VStack(alignment: .leading, spacing: FadioSpacing.xs) {
            Text("social.challenge.invitation.note")
                .font(.footnote)
                .foregroundStyle(.fadioInk2)
                .fixedSize(horizontal: false, vertical: true)
            Button {
                answer(true)
                Haptics.success()
            } label: {
                Text("social.challenge.join")
            }
            .buttonStyle(.fadioPrimary)
            Button {
                answer(false)
            } label: {
                Text("social.challenge.decline")
            }
            .buttonStyle(.fadioSecondaryWide)
        }
    }

    @ViewBuilder
    private var status: some View {
        switch summary.status {
        case .active:
            Text("social.challenge.daysLeft \(summary.daysLeft)")
                .font(.caption.weight(.bold))
                .foregroundStyle(.fadioInk2)
        case .completed:
            Label("social.challenge.completed", systemImage: "checkmark.seal.fill")
                .font(.caption.weight(.bold))
                .foregroundStyle(.fadioSuccessText)
        case .upcoming:
            Text("social.challenge.upcoming")
                .font(.caption.weight(.bold))
                .foregroundStyle(.fadioInk2)
        case .ended:
            Text("social.challenge.ended")
                .font(.caption.weight(.bold))
                .foregroundStyle(.fadioInk2)
        }
    }

    /// Moi (ma photo de profil), un ami connu par identifiant ou pseudo (sa photo), sinon le nom seul (initiales).
    private func person(for standing: ChallengeSummary.Standing) -> PersonRow {
        if standing.isMe { return app.youMe ?? PersonRow(id: standing.id) }
        return standing.friend(among: friends)
            ?? PersonRow(id: standing.id, name: standing.name, username: standing.username, avatarURL: standing.avatarURL)
    }

    private func standingRow(_ standing: ChallengeSummary.Standing) -> some View {
        let fraction = challenge.target > 0 ? min(max(standing.value / challenge.target, 0), 1) : 0
        return VStack(alignment: .leading, spacing: FadioSpacing.xxs) {
            HStack(spacing: FadioSpacing.xs) {
                Text(verbatim: "\(standing.rank)")
                    .font(.subheadline.weight(.heavy).monospacedDigit())
                    .foregroundStyle(.fadioInk2)
                    .frame(minWidth: 20, alignment: .leading)
                UserAvatar(person: person(for: standing), size: 28)
                if standing.isMe {
                    Text("social.you")
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(.fadioVioletText)
                } else {
                    Text(verbatim: standing.name ?? "")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.fadioInk)
                }
                Spacer(minLength: FadioSpacing.xs)
                Text(verbatim: SocialFormat.number(standing.value))
                    .font(.subheadline.weight(.heavy).monospacedDigit())
                    .foregroundStyle(.fadioInk)
            }
            FadioProgressBar(progress: fraction, color: standing.isMe ? .fadioViolet : .fadioCoral, height: 6)
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(standing.isMe ? .isSelected : [])
    }
}

private struct SocialChallengesEmpty: View {
    @Environment(AppRouter.self) private var router

    var body: some View {
        FadioEmptyCard(pose: .flame, title: "social.challenge.empty.title", message: "social.challenge.empty.message") {
            Button {
                router.present(.social(.newChallenge))
            } label: {
                Label("social.challenge.create", systemImage: "plus")
            }
            .buttonStyle(.fadioPrimary)
        }
    }
}

/// La liste des défis seule (feuille `SocialSheet.challenges`).
struct SocialChallengesScreen: View {
    @Environment(\.fadioContext) private var context
    @Environment(AppModel.self) private var app

    var body: some View {
        SocialChallengesScreenContent(
            model: SocialChallengesModel(
                context: context,
                book: SocialChallengeBook(store: UserDefaultsSocialChallengeStore(userID: app.userID))),
            home: SocialHomeModel(context: context, currentUserID: app.profile?.id))
    }
}

private struct SocialChallengesScreenContent: View {
    @State private var model: SocialChallengesModel
    /// Ouverte seule (lien profond, feuille), la liste n'a pas les amis de l'onglet Social : elle les lit
    /// elle-même, pour les photos des participants.
    @State private var home: SocialHomeModel
    @Environment(AppModel.self) private var app

    init(model: SocialChallengesModel, home: SocialHomeModel) {
        _model = State(wrappedValue: model)
        _home = State(wrappedValue: home)
    }

    var body: some View {
        ScrollView {
            SocialChallengesSection(model: model, friends: home.friendList)
                .padding(FadioSpacing.m)
        }
        .background(.fadioBackground)
        .navigationTitle("social.section.challenges")
        .task(id: app.syncGeneration) { await model.load(label: YouSyncLabel.challenge) }
        .task(id: app.syncGeneration) { await home.load() }
        .youWriteErrorAlert($model.writeError)
    }
}

/// Créer un défi : un modèle tout prêt ou sur mesure, et les amis à inviter.
struct SocialNewChallengeView: View {
    /// L'ami déjà coché (depuis son profil).
    var friendID: String?
    @Environment(\.fadioContext) private var context
    @Environment(AppModel.self) private var app

    var body: some View {
        SocialNewChallengeContent(
            model: SocialChallengesModel(context: context,
                                         book: SocialChallengeBook(store: UserDefaultsSocialChallengeStore(userID: app.userID))),
            friends: SocialHomeModel(context: context, currentUserID: app.profile?.id), friendID: friendID)
    }
}

private struct SocialNewChallengeContent: View {
    @State private var model: SocialChallengesModel
    @State private var friends: SocialHomeModel
    @State private var metric: ChallengeMetric = .workouts
    @State private var period: ChallengePeriod = .month
    @State private var target: Double = 12
    @State private var invited: Set<String>
    @Environment(\.dismiss) private var dismiss

    init(model: SocialChallengesModel, friends: SocialHomeModel, friendID: String?) {
        _model = State(wrappedValue: model)
        _friends = State(wrappedValue: friends)
        _invited = State(wrappedValue: friendID.map { [$0] } ?? [])
    }

    var body: some View {
        Form {
            Section("social.challenge.templates") {
                ForEach(ChallengeTemplate.all) { template in
                    Button {
                        Haptics.selection()
                        metric = template.metric
                        period = template.period
                        target = template.target
                    } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(SocialChallengeText.goal(template.metric, target: Int(template.target)))
                                    .foregroundStyle(.fadioInk)
                                Text(SocialChallengeText.period(template.period))
                                    .font(.caption)
                                    .foregroundStyle(.fadioInk2)
                            }
                            Spacer()
                            if template.metric == metric && template.period == period && template.target == target {
                                Image(systemName: "checkmark")
                                    .foregroundStyle(.fadioVioletText)
                                    .accessibilityHidden(true)
                            }
                        }
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(template.metric == metric && template.period == period && template.target == target ? .isSelected : [])
                }
            }
            .listRowBackground(Color.fadioSurface)
            Section("social.challenge.custom") {
                Picker("social.challenge.metric", selection: $metric) {
                    ForEach(ChallengeMetric.allCases, id: \.self) { value in
                        Text(SocialChallengeText.metric(value)).tag(value)
                    }
                }
                Picker("social.challenge.period", selection: $period) {
                    ForEach(ChallengePeriod.allCases, id: \.self) { value in
                        Text(SocialChallengeText.period(value)).tag(value)
                    }
                }
                .pickerStyle(.segmented)
                Stepper(value: $target, in: ChallengeTemplate.bounds(for: metric, period: period),
                        step: ChallengeTemplate.step(for: metric)) {
                    Text(SocialChallengeText.goal(metric, target: Int(target.rounded())))
                        .monospacedDigit()
                }
            }
            .listRowBackground(Color.fadioSurface)
            Section {
                if friends.friendList.isEmpty {
                    Text("you.friends.none")
                        .foregroundStyle(.fadioInk2)
                }
                ForEach(friends.friendList) { friend in
                    Button {
                        if invited.contains(friend.id) { invited.remove(friend.id) } else { invited.insert(friend.id) }
                    } label: {
                        HStack {
                            YouPersonLine(person: friend)
                            Spacer()
                            Image(systemName: checkIcon(invited.contains(friend.id)))
                                .foregroundStyle(invited.contains(friend.id) ? Color.fadioVioletText : Color.fadioInk3)
                                .accessibilityHidden(true)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(invited.contains(friend.id) ? .isSelected : [])
                }
            } header: {
                Text("social.challenge.friends")
            } footer: {
                Text("social.challenge.friends.note")
            }
            .listRowBackground(Color.fadioSurface)
        }
        .fadioGroupedBackground()
        .navigationTitle("social.challenge.new")
        .navigationBarTitleDisplayMode(.inline)
        .onChange(of: metric) { clampTarget() }
        .onChange(of: period) { clampTarget() }
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("social.challenge.createShort") {
                    model.create(metric: metric, period: period, target: target, friendIDs: Array(invited).sorted())
                    Haptics.success()
                    dismiss()
                }
            }
        }
        .task { await friends.load() }
    }

    private func checkIcon(_ selected: Bool) -> String {
        selected ? "checkmark.circle.fill" : "circle"
    }

    private func clampTarget() {
        let bounds = ChallengeTemplate.bounds(for: metric, period: period)
        target = min(max(target, bounds.lowerBound), bounds.upperBound)
    }
}

enum SocialChallengeText {
    static func period(_ period: ChallengePeriod) -> LocalizedStringKey {
        switch period {
        case .week: return "social.challenge.period.week"
        case .month: return "social.challenge.period.month"
        }
    }

    static func metric(_ metric: ChallengeMetric) -> LocalizedStringKey {
        switch metric {
        case .workouts: return "social.challenge.metric.workouts"
        case .activeDays: return "social.challenge.metric.activeDays"
        case .minutes: return "social.challenge.metric.minutes"
        case .calories: return "social.challenge.metric.calories"
        }
    }

    static func goal(_ metric: ChallengeMetric, target: Int) -> LocalizedStringKey {
        switch metric {
        case .workouts: return "social.challenge.goal.workouts \(target)"
        case .activeDays: return "social.challenge.goal.activeDays \(target)"
        case .minutes: return "social.challenge.goal.minutes \(target)"
        case .calories: return "social.challenge.goal.calories \(target)"
        }
    }

    static func icon(_ metric: ChallengeMetric) -> String {
        switch metric {
        case .workouts: return "dumbbell.fill"
        case .activeDays: return "calendar"
        case .minutes: return "stopwatch"
        case .calories: return "flame.fill"
        }
    }
}
