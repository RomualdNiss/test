import SwiftUI
import FadioFeatures

// Classement entre amis (lot Social) : XP, série ou niveau ; podium, reste de la liste, écart avec la personne devant.

/// La partie « Classement » de l'onglet Social (et la feuille `SocialSheet.leaderboard`).
struct SocialLeaderboardSection: View {
    @Bindable var model: SocialLeaderboardModel
    @Environment(AppRouter.self) private var router

    var body: some View {
        VStack(alignment: .leading, spacing: FadioSpacing.s) {
            metricChips
            if model.metric.hasPeriod {
                Picker("social.leaderboard.period", selection: $model.period) {
                    Text("social.leaderboard.period.week").tag(SocialLeaderboardPeriod.week)
                    Text("social.leaderboard.period.month").tag(SocialLeaderboardPeriod.month)
                }
                .pickerStyle(.segmented)
                .accessibilityIdentifier("social.leaderboard.periodPicker")
                .onChange(of: model.period) {
                    Haptics.selection()
                    Task { await model.load() }
                }
            }
            if model.state.isStale { YouStaleNote() }
            content
            Button {
                router.present(.you(.badges))
            } label: {
                Label("social.leaderboard.badges", systemImage: "rosette")
            }
            .buttonStyle(.fadioSecondaryWide)
        }
    }

    /// Ce qu'on compare : une rangée de pastilles, qui ne défile que de gauche à droite.
    private var metricChips: some View {
        ScrollViewReader { proxy in
            chipRow
                // La pastille choisie revient en entier à l'écran.
                .onChange(of: model.metric) { _, metric in
                    withAnimation(FadioMotion.snappy) { proxy.scrollTo(metric, anchor: .center) }
                }
        }
    }

    private var chipRow: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: FadioSpacing.xs) {
                ForEach(SocialLeaderboardMetric.allCases, id: \.self) { metric in
                    let isOn = model.metric == metric
                    Button {
                        guard !isOn else { return }
                        Haptics.selection()
                        model.metric = metric
                        Task { await model.load() }
                    } label: {
                        Label {
                            Text(SocialLeaderboardText.metric(metric))
                        } icon: {
                            Image(systemName: SocialLeaderboardText.symbol(metric))
                        }
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(isOn ? Color.white : Color.fadioVioletText)
                        .padding(.horizontal, FadioSpacing.s)
                        .frame(minHeight: 44)
                        .background(isOn ? Color.fadioViolet : Color.fadioViolet.opacity(0.12), in: Capsule())
                        .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(isOn ? .isSelected : [])
                    .accessibilityIdentifier("social.leaderboard.chip-\(metric.rawValue)")
                }
            }
        }
        .scrollBounceBehavior(.basedOnSize, axes: .vertical)
        .scrollClipDisabled()
        .accessibilityLabel(Text("social.leaderboard.metric"))
    }

    private var soonCard: some View {
        FadioCard {
            VStack(spacing: FadioSpacing.s) {
                Image(systemName: SocialLeaderboardText.symbol(model.metric))
                    .font(.largeTitle)
                    .foregroundStyle(.fadioVioletText)
                    .accessibilityHidden(true)
                Text("social.leaderboard.soon.title")
                    .font(.headline)
                Text("social.leaderboard.soon.message")
                    .font(.subheadline)
                    .foregroundStyle(.fadioInk2)
                    .multilineTextAlignment(.center)
            }
            .frame(maxWidth: .infinity)
        }
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private var content: some View {
        switch model.state {
        case .idle, .loading(.none):
            ProgressView()
                .frame(maxWidth: .infinity, minHeight: 120)
                .accessibilityLabel(Text("state.loading"))
        case .failed(let error, .none):
            FadioCard {
                Text(verbatim: error.userMessage)
                    .foregroundStyle(.fadioInk2)
                Button("action.retry") { Task { await model.load() } }
                    .buttonStyle(.fadioSecondary)
            }
        default:
            let rows = model.rows
            if model.isUnavailable {
                soonCard
            } else if rows.isEmpty {
                FadioCard {
                    VStack(spacing: FadioSpacing.s) {
                        Image(systemName: "trophy")
                            .font(.largeTitle)
                            .foregroundStyle(.fadioAmberText)
                            .accessibilityHidden(true)
                        Text("you.leaderboard.empty.title")
                            .font(.headline)
                        Text("you.leaderboard.empty.message")
                            .font(.subheadline)
                            .foregroundStyle(.fadioInk2)
                            .multilineTextAlignment(.center)
                    }
                    .frame(maxWidth: .infinity)
                }
            } else {
                if let gap = SocialRanking.gapToNext(rows) {
                    gapCard(gap)
                }
                SocialPodium(rows: SocialRanking.podium(rows), metric: model.metric)
                let rest = SocialRanking.rest(rows)
                if !rest.isEmpty {
                    FadioCard(spacing: 0) {
                        ForEach(rest) { ranked in
                            SocialRankRow(ranked: ranked, metric: model.metric)
                            if ranked.id != rest.last?.id {
                                Divider()
                            }
                        }
                    }
                }
            }
        }
    }

    private func gapCard(_ gap: SocialRankGap) -> some View {
        let name = gap.ahead.row.user.map(PersonRow.init)?.title ?? String(localized: "you.person.unknown")
        return FadioCard(style: .tinted(.fadioViolet)) {
            Label {
                Text("social.leaderboard.gap \(SocialLeaderboardText.value(gap.gap, metric: model.metric)) \(name)")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.fadioInk)
                    .fixedSize(horizontal: false, vertical: true)
            } icon: {
                Image(systemName: "arrow.up.right")
                    .foregroundStyle(.fadioVioletText)
            }
        }
    }
}

/// Le podium : 2e, 1er (plus haut), 3e. En très grand texte, il passe en colonne.
private struct SocialPodium: View {
    let rows: [SocialRankedRow]
    let metric: SocialLeaderboardMetric
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        FadioCard {
            if typeSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: FadioSpacing.s) {
                    ForEach(rows.sorted(by: { $0.rank < $1.rank })) { ranked in
                        SocialRankRow(ranked: ranked, metric: metric)
                    }
                }
            } else {
                HStack(alignment: .bottom, spacing: FadioSpacing.s) {
                    ForEach(rows) { ranked in
                        step(ranked)
                    }
                }
            }
        }
    }

    private func step(_ ranked: SocialRankedRow) -> some View {
        let person = ranked.row.user.map(PersonRow.init)
        let height: CGFloat = ranked.rank == 1 ? 72 : (ranked.rank == 2 ? 52 : 40)
        return VStack(spacing: FadioSpacing.xxs) {
            YouAvatar(person: person, size: ranked.rank == 1 ? 56 : 44)
                .overlay(Circle().stroke(ranked.isMe ? Color.fadioViolet : Color.clear, lineWidth: 3))
            Group {
                if ranked.isMe { Text("social.you") } else { YouPersonName(person: person) }
            }
            .font(.subheadline.weight(.bold))
            .foregroundStyle(ranked.isMe ? Color.fadioVioletText : Color.fadioInk)
            .lineLimit(1)
            Text(verbatim: SocialLeaderboardText.value(ranked.score, metric: metric))
                .font(.caption.weight(.semibold).monospacedDigit())
                .foregroundStyle(.fadioInk2)
            ZStack {
                UnevenRoundedRectangle(topLeadingRadius: FadioRadius.control, topTrailingRadius: FadioRadius.control,
                                       style: .continuous)
                    .fill(ranked.rank == 1 ? Color.fadioAmber.opacity(0.35) : Color.fadioSurface2)
                Text(verbatim: "\(ranked.rank)")
                    .font(.title3.weight(.heavy).monospacedDigit())
                    .foregroundStyle(ranked.rank == 1 ? Color.fadioAmberText : Color.fadioInk2)
            }
            .frame(height: height)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(SocialLeaderboardText.accessibility(ranked, metric: metric, person: person))
        .accessibilityAddTraits(ranked.isMe ? .isSelected : [])
    }
}

/// Une ligne de classement.
struct SocialRankRow: View {
    let ranked: SocialRankedRow
    let metric: SocialLeaderboardMetric

    var body: some View {
        let person = ranked.row.user.map(PersonRow.init)
        HStack(spacing: FadioSpacing.s) {
            Text(verbatim: "\(ranked.rank)")
                .font(.headline.monospacedDigit())
                .foregroundStyle(.fadioInk2)
                .frame(minWidth: 24)
            YouAvatar(person: person, size: 36)
            VStack(alignment: .leading, spacing: 2) {
                if ranked.isMe {
                    Text("social.you").font(.body.weight(.bold)).foregroundStyle(.fadioVioletText)
                } else {
                    YouPersonName(person: person).font(.body.weight(.semibold)).foregroundStyle(.fadioInk)
                }
                if let level = ranked.row.level, metric != .level {
                    Text("you.level \(level)")
                        .font(.caption)
                        .foregroundStyle(.fadioInk2)
                }
            }
            Spacer(minLength: FadioSpacing.xs)
            if metric == .streak, (ranked.score ?? 0) > 0 {
                Image(systemName: "flame.fill")
                    .foregroundStyle(.fadioAmber)
                    .accessibilityHidden(true)
            }
            Text(verbatim: SocialLeaderboardText.value(ranked.score, metric: metric))
                .font(.body.weight(.heavy).monospacedDigit())
                .foregroundStyle(.fadioInk)
        }
        .padding(.vertical, FadioSpacing.xs)
        .frame(minHeight: 44)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(SocialLeaderboardText.accessibility(ranked, metric: metric, person: person))
        .accessibilityAddTraits(ranked.isMe ? .isSelected : [])
    }
}

enum SocialLeaderboardText {
    static func metric(_ metric: SocialLeaderboardMetric) -> LocalizedStringKey {
        switch metric {
        case .sessions: return "social.leaderboard.metric.sessions"
        case .steps: return "social.leaderboard.metric.steps"
        case .volume: return "social.leaderboard.metric.volume"
        case .xp: return "social.leaderboard.metric.xp"
        case .streak: return "social.leaderboard.metric.streak"
        case .level: return "social.leaderboard.metric.level"
        }
    }

    static func symbol(_ metric: SocialLeaderboardMetric) -> String {
        switch metric {
        case .sessions: return "dumbbell.fill"
        case .steps: return "figure.walk"
        case .volume: return "scalemass.fill"
        case .streak: return "flame.fill"
        case .xp: return "star.fill"
        case .level: return "chart.bar.fill"
        }
    }

    /// « 1 840 XP », « 12 jours », « Niveau 7 » (valeur formatée pour l'affichage).
    static func value(_ score: Double?, metric: SocialLeaderboardMetric) -> String {
        guard let score else { return "–" }
        let whole = Int(score.rounded())
        switch metric {
        case .sessions: return String(localized: "social.leaderboard.sessions \(whole)")
        case .steps: return String(localized: "social.leaderboard.steps \(Format.whole(score))")
        case .volume: return WorkoutText.volume(score)
        case .xp: return String(localized: "you.xp \(Format.whole(score))")
        case .streak: return String(localized: "you.days \(whole)")
        case .level: return String(localized: "you.level \(whole)")
        }
    }

    static func accessibility(_ ranked: SocialRankedRow, metric: SocialLeaderboardMetric, person: PersonRow?) -> Text {
        let name = ranked.isMe ? String(localized: "social.you") : (person?.title ?? String(localized: "you.person.unknown"))
        return Text("social.leaderboard.a11y \(ranked.rank) \(name) \(value(ranked.score, metric: metric))")
    }
}

/// La feuille du classement détaillé.
struct SocialLeaderboardScreen: View {
    @Environment(\.fadioContext) private var context
    @Environment(AppModel.self) private var app

    var body: some View {
        SocialLeaderboardScreenContent(model: SocialLeaderboardModel(context: context, currentUserID: app.profile?.id))
    }
}

private struct SocialLeaderboardScreenContent: View {
    @State private var model: SocialLeaderboardModel
    @Environment(AppModel.self) private var app

    init(model: SocialLeaderboardModel) {
        _model = State(wrappedValue: model)
    }

    var body: some View {
        ScrollView {
            SocialLeaderboardSection(model: model)
                .padding(FadioSpacing.m)
        }
        .background(.fadioBackground)
        .navigationTitle("you.leaderboard.title")
        .task(id: app.syncGeneration) { await model.load() }
    }
}
