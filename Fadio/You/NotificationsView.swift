import SwiftUI
import FadioFeatures

/// Mes notifications, regroupées par jour ; un appui marque lu et ouvre la cible.
struct YouNotificationsView: View {
    @Environment(\.fadioContext) private var context

    var body: some View {
        NotificationsContent(model: NotificationsModel(context: context), context: context)
    }
}

private struct NotificationsContent: View {
    @State private var model: NotificationsModel
    let context: FadioContext
    @Environment(AppModel.self) private var app
    @Environment(AppRouter.self) private var router
    @Environment(\.openYouRoute) private var openYouRoute

    init(model: NotificationsModel, context: FadioContext) {
        _model = State(wrappedValue: model)
        self.context = context
    }

    private func open(_ group: NotificationGroup) {
        if let target = group.target {
            if let openYouRoute { openYouRoute(target) } else { router.present(.you(target)) }
        }
        Task { await model.markRead(group, label: YouSyncLabel.notification) }
    }

    var body: some View {
        YouLoadableContent(state: model.state, isEmpty: { $0.isEmpty }, retry: { await model.load() }) {
            FadioEmptyState(pose: .nap, title: "you.notifications.empty.title", message: "you.notifications.empty.message")
        } content: { _, stale in
            List {
                if stale { YouStaleNote() }
                ForEach(model.sections) { section in
                    Section {
                        ForEach(section.groups) { group in
                            // Un seul bouton : il marque lu et, s'il y a une cible, l'empile dans la pile qui porte la
                            // vue (profil, feuille). Sans cible, pas de chevron.
                            Button {
                                open(group)
                            } label: {
                                HStack(spacing: 8) {
                                    NotificationRow(group: group)
                                    if group.target != nil {
                                        Image(systemName: "chevron.right")
                                            .font(.footnote.weight(.semibold))
                                            .foregroundStyle(.fadioInk3)
                                            .accessibilityHidden(true)
                                    }
                                }
                            }
                            .buttonStyle(.plain)
                        }
                        // Fond de ligne explicite : c'est aussi la couleur du liseré des pastilles.
                        .listRowBackground(Color.fadioSurface)
                    } header: {
                        YouDayHeader(day: section.day, context: context)
                    }
                }
                if model.canLoadMore {
                    ProgressView()
                        .frame(maxWidth: .infinity)
                        .task { await model.loadMore() }
                }
            }
        }
        .scrollContentBackground(.hidden)
        .background(.fadioBackground)
        .navigationTitle("you.notifications.title")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button("you.notifications.readAll") {
                    Task { await model.markAllRead(label: YouSyncLabel.notification) }
                }
                .disabled(model.unreadCount == 0)
            }
        }
        .task(id: app.syncGeneration) { await model.load() }
        .youWriteErrorAlert($model.writeError)
    }
}

private struct NotificationRow: View {
    let group: NotificationGroup

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            NotificationVisualView(group: group)
            VStack(alignment: .leading, spacing: 4) {
                sentence
                    .font(.subheadline)
                    .fixedSize(horizontal: false, vertical: true)
                YouRelativeTime(date: group.latest)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
            if !group.isRead {
                Circle()
                    .fill(Color.fadioViolet)
                    .frame(width: 10, height: 10)
                    .accessibilityHidden(true)
            }
        }
        .padding(.vertical, 4)
        .frame(minHeight: 44)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityValue(group.isRead ? Text(verbatim: "") : Text("you.notifications.unread"))
    }

    private var name: String {
        group.actors.first?.title ?? String(localized: "you.person.unknown")
    }

    /// « 2 autres personnes » (pluriel géré par le catalogue).
    private func othersText(_ count: Int) -> String {
        String(localized: "you.notifications.others \(count)")
    }

    @ViewBuilder
    private var sentence: some View {
        let others = group.otherActorCount
        let details = group.details
        switch group.kind {
        case .reaction:
            others > 0 ? Text("you.notifications.reaction.many \(name) \(othersText(others))") : Text("you.notifications.reaction \(name)")
        case .comment:
            others > 0 ? Text("you.notifications.comment.many \(name) \(othersText(others))") : Text("you.notifications.comment \(name)")
        case .reply:
            Text("you.notifications.reply \(name)")
        case .mention:
            Text("you.notifications.mention \(name)")
        case .friendRequest:
            Text("you.notifications.friendRequest \(name)")
        case .friendAccepted:
            Text("you.notifications.friendAccepted \(name)")
        case .post:
            Text("you.notifications.post \(name)")
        case .challenge:
            if let message = group.message {
                Text(verbatim: message)
            } else if group.isChallengeAccepted {
                Text("you.notifications.challenge.accepted \(name)")
            } else {
                Text("you.notifications.challenge \(name)")
            }
        case .badge:
            if let badge = details.badgeName {
                Text("you.notifications.badge.named \(badge)")
            } else if let message = group.message {
                Text(verbatim: message)
            } else {
                Text("you.notifications.badge")
            }
        case .levelUp:
            if let level = details.level { Text("you.notifications.level \(level)") } else { Text("you.notifications.level.generic") }
        case .objective:
            if let title = details.objectiveTitle {
                Text("you.notifications.objective \(title)")
            } else {
                Text("you.notifications.objective.generic")
            }
        case .streak:
            if let message = group.message { Text(verbatim: message) } else { Text("you.notifications.streak") }
        case .encouragement:
            if let message = group.message { Text(verbatim: message) } else { Text("you.notifications.encouragement") }
        case .system:
            if let message = group.message { Text(verbatim: message) } else { Text("you.notifications.system") }
        case .other:
            if let message = group.message { Text(verbatim: message) } else { Text("you.notifications.other") }
        }
    }
}

/// Le visuel à gauche d'une notification : la photo de l'auteur (avec une pastille de la sorte) pour le social,
/// une pastille colorée pour mes badges, niveaux, objectifs et séries, la mascotte ou l'identité Fadio sinon.
/// Décoratif : la phrase à côté porte le sens.
private struct NotificationVisualView: View {
    let group: NotificationGroup
    @ScaledMetric private var side: CGFloat = 40
    /// La pastille de la sorte, petite : un repère, pas un second avatar.
    @ScaledMetric private var kindBadgeSide: CGFloat = 15

    var body: some View {
        Group {
            switch group.visual {
            case .person:
                ZStack(alignment: .bottomTrailing) {
                    YouAvatar(person: group.actors.first, size: 40)
                    Image(systemName: kindSymbol)
                        .font(.system(size: kindBadgeSide * 0.5, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: kindBadgeSide, height: kindBadgeSide)
                        .background(kindColor, in: Circle())
                        // Liseré de la couleur de la ligne : la pastille se détache de la photo.
                        .padding(2)
                        .background(Color.fadioSurface, in: Circle())
                        // Poussée hors du coin : elle ne mord jamais sur les initiales.
                        .offset(x: kindBadgeSide * 0.35, y: kindBadgeSide * 0.35)
                }
            case .mascot:
                MascotView(pose: .thumbs, size: side * 0.86)
                    .frame(width: side, height: side)
                    .background(Color.fadioViolet.opacity(0.12), in: Circle())
            case .fadio:
                MascotView(pose: .icon, size: side * 0.7)
                    .frame(width: side, height: side)
                    .background(Color.fadioSurface2, in: Circle())
                    .overlay(Circle().strokeBorder(Color.fadioVioletFill, lineWidth: 2))
            case .badge:
                BadgeMedal(art: .make(key: group.details.badgeKey), tier: BadgeTier(group.details.badgeTier), size: 32)
                    .frame(width: side, height: side)
            case .level, .objective, .streak, .bell:
                Image(systemName: visualSymbol)
                    .font(.system(size: side * 0.46, weight: .bold))
                    .foregroundStyle(visualColor)
                    .frame(width: side, height: side)
                    .background(visualColor.opacity(0.16), in: Circle())
                    .overlay(Circle().strokeBorder(visualColor.opacity(0.35), lineWidth: 1.5))
            }
        }
        .accessibilityHidden(true)
    }

    /// La petite pastille posée sur la photo : ce qu'a fait la personne.
    private var kindSymbol: String {
        switch group.kind {
        case .reaction: return "heart.fill"
        case .comment, .reply, .mention: return "bubble.left.fill"
        case .friendRequest, .friendAccepted: return "person.fill.badge.plus"
        case .post: return "dumbbell.fill"
        case .challenge: return "flag.checkered"
        default: return "bell.fill"
        }
    }

    /// Une couleur par sorte : réactions en corail (effort), commentaires en violet, amis en bleu.
    private var kindColor: Color {
        switch group.kind {
        case .reaction, .challenge: return .fadioCoral
        case .comment, .reply, .mention, .post: return .fadioViolet
        case .friendRequest, .friendAccepted: return .fadioSky
        default: return .fadioInk3
        }
    }

    private var visualSymbol: String {
        switch group.visual {
        case .level: return "star.fill"
        case .objective: return "target"
        case .streak: return "flame.fill"
        default: return "bell.fill"
        }
    }

    /// Niveaux en ambre, objectifs en vert, séries en corail, la cloche en violet.
    private var visualColor: Color {
        switch group.visual {
        case .level: return .fadioAmberText
        case .objective: return .fadioSuccessText
        case .streak: return .fadioCoralText
        default: return .fadioVioletText
        }
    }
}

/// « Aujourd'hui », « Hier », ou la date (dans le fuseau du profil).
struct YouDayHeader: View {
    let day: DayKey?
    let context: FadioContext

    private var style: Date.FormatStyle {
        var style = Date.FormatStyle.dateTime.weekday(.wide).day().month(.wide)
        style.timeZone = context.timeZone()
        return style
    }

    var body: some View {
        if let day {
            switch DayMoment.of(day, in: context) {
            case .today: Text("you.day.today")
            case .yesterday: Text("you.day.yesterday")
            case .day: context.dayText(context.startOfDay(day), style)
            }
        } else {
            Text("you.day.earlier")
        }
    }
}
