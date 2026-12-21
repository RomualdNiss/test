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

    init(model: NotificationsModel, context: FadioContext) {
        _model = State(wrappedValue: model)
        self.context = context
    }

    var body: some View {
        YouLoadableContent(state: model.state, isEmpty: { $0.isEmpty }, retry: { await model.load() }) {
            YouEmptyView(title: "you.notifications.empty.title", message: "you.notifications.empty.message", symbol: "bell")
        } content: { _, stale in
            List {
                if stale { YouStaleNote() }
                ForEach(model.sections) { section in
                    Section {
                        ForEach(section.groups) { group in
                            // Une cible : lien par valeur, empilé dans la pile qui porte la vue (profil,
                            // feuille), au-dessus d'elle. Sans cible : l'appui marque lu, sans chevron.
                            if let target = group.target {
                                NavigationLink(value: target) {
                                    NotificationRow(group: group)
                                }
                                .simultaneousGesture(TapGesture().onEnded {
                                    Task { await model.markRead(group, label: YouSyncLabel.notification) }
                                })
                            } else {
                                Button {
                                    Task { await model.markRead(group, label: YouSyncLabel.notification) }
                                } label: {
                                    NotificationRow(group: group)
                                }
                                .buttonStyle(.plain)
                            }
                        }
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
            ZStack(alignment: .bottomTrailing) {
                YouAvatar(person: group.actors.first, size: 40)
                Image(systemName: symbol)
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(.white)
                    .padding(4)
                    .background(badgeColor, in: Circle())
                    .accessibilityHidden(true)
            }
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

    private var symbol: String {
        switch group.kind {
        case .reaction: return "heart.fill"
        case .comment, .reply, .mention: return "bubble.left.fill"
        case .friendRequest, .friendAccepted: return "person.fill.badge.plus"
        case .badge: return "rosette"
        case .other: return "bell.fill"
        }
    }

    /// Une couleur par sorte : réactions en corail (effort), commentaires en violet, amis en bleu, badges en ambre.
    private var badgeColor: Color {
        switch group.kind {
        case .reaction: return .fadioCoral
        case .comment, .reply, .mention: return .fadioViolet
        case .friendRequest, .friendAccepted: return .fadioSky
        case .badge: return .fadioAmber
        case .other: return .fadioInk3
        }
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
        case .badge:
            if let message = group.message { Text(verbatim: message) } else { Text("you.notifications.badge") }
        case .other:
            if let message = group.message { Text(verbatim: message) } else { Text("you.notifications.other") }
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
            if day == context.today {
                Text("you.day.today")
            } else if day == context.today.adding(days: -1) {
                Text("you.day.yesterday")
            } else {
                Text(context.startOfDay(day), format: style)
            }
        } else {
            Text("you.day.earlier")
        }
    }
}
