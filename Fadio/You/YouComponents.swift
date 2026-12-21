import SwiftUI
import FadioFeatures

/// Ce dont les écrans du domaine Toi ont besoin de l'app.
extension AppModel {
    /// Moi, tel que le social me montre.
    var youMe: PersonRow? {
        guard let profile else { return nil }
        return PersonRow(id: profile.id, name: profile.displayName ?? profile.firstName, username: profile.username,
                         avatarURL: profile.avatarUrl.flatMap(SafeURL.http))
    }
}

/// Avatar rond : la photo si elle existe, sinon les initiales. Décoratif pour VoiceOver (le nom est lu à côté).
struct YouAvatar: View {
    let person: PersonRow?
    var size: CGFloat = 40
    @ScaledMetric private var scale: CGFloat = 1

    var body: some View {
        let side = size * scale
        Group {
            if let url = person?.avatarURL {
                AsyncImage(url: url) { image in
                    image.resizable().scaledToFill()
                } placeholder: {
                    initials
                }
            } else {
                initials
            }
        }
        .frame(width: side, height: side)
        .clipShape(Circle())
        .accessibilityHidden(true)
    }

    private var initials: some View {
        ZStack {
            Circle().fill(Color.fadioViolet.opacity(0.16))
            Text(verbatim: person?.initials ?? "?")
                .font(.system(size: size * scale * 0.38, weight: .heavy, design: .rounded))
                .foregroundStyle(Color.fadioVioletText)
        }
    }
}

/// Le nom d'une personne, ou « Quelqu'un » si le serveur ne le donne pas.
struct YouPersonName: View {
    let person: PersonRow?

    var body: some View {
        if let title = person?.title {
            Text(verbatim: title)
        } else {
            Text("you.person.unknown")
        }
    }
}

/// Les trois réactions, avec compteurs. Chaque bouton fait 44 pt et dit son état à VoiceOver.
struct YouReactionBar: View {
    let reactions: ReactionSummary
    var isEnabled = true
    let toggle: (ReactionType) -> Void

    var body: some View {
        HStack(spacing: 8) {
            ForEach(ReactionType.allCases, id: \.self) { type in
                let mine = reactions.isMine(type)
                let count = reactions.count(for: type)
                Button {
                    toggle(type)
                } label: {
                    HStack(spacing: 4) {
                        Text(verbatim: YouReactionStyle.emoji(type))
                        if count > 0 {
                            Text(count, format: .number)
                                .monospacedDigit()
                        }
                    }
                    .font(.subheadline.weight(mine ? .bold : .regular))
                    .padding(.horizontal, 10)
                    .frame(minWidth: 44, minHeight: 44)
                    .background(mine ? Color.fadioViolet.opacity(0.18) : Color.fadioSurface2, in: Capsule())
                }
                .buttonStyle(.plain)
                .disabled(!isEnabled)
                .accessibilityLabel(Text(YouReactionStyle.name(type)))
                .accessibilityValue(Text("you.reaction.count \(count)"))
                .accessibilityAddTraits(mine ? .isSelected : [])
            }
        }
    }
}

enum YouReactionStyle {
    static func emoji(_ type: ReactionType) -> String {
        switch type {
        case .like: return "👍"
        case .fire: return "🔥"
        case .strong: return "💪"
        }
    }

    static func name(_ type: ReactionType) -> LocalizedStringKey {
        switch type {
        case .like: return "you.reaction.like"
        case .fire: return "you.reaction.fire"
        case .strong: return "you.reaction.strong"
        }
    }
}

enum YouReportText {
    static func reason(_ reason: ReportReason) -> LocalizedStringKey {
        switch reason {
        case .spam: return "you.report.reason.spam"
        case .abuse: return "you.report.reason.abuse"
        case .harassment: return "you.report.reason.harassment"
        case .misinformation: return "you.report.reason.misinformation"
        case .other: return "you.report.reason.other"
        }
    }
}

/// Les motifs de signalement, dans une boîte de confirmation.
struct YouReportDialog: ViewModifier {
    @Binding var isPresented: Bool
    let report: (ReportReason) -> Void

    func body(content: Content) -> some View {
        content.confirmationDialog("you.report.title", isPresented: $isPresented, titleVisibility: .visible) {
            ForEach(ReportReason.allCases, id: \.self) { reason in
                Button(YouReportText.reason(reason)) { report(reason) }
            }
            Button("action.cancel", role: .cancel) {}
        } message: {
            Text("you.report.message")
        }
    }
}

extension View {
    func youReportDialog(isPresented: Binding<Bool>, report: @escaping (ReportReason) -> Void) -> some View {
        modifier(YouReportDialog(isPresented: isPresented, report: report))
    }

    /// Une erreur d'écriture refusée tout de suite (pas de session, stockage plein…).
    func youWriteErrorAlert(_ error: Binding<APIError?>) -> some View {
        alert("state.error.title", isPresented: Binding(get: { error.wrappedValue != nil }, set: { if !$0 { error.wrappedValue = nil } })) {
            Button("action.ok", role: .cancel) {}
        } message: {
            Text(verbatim: error.wrappedValue?.userMessage ?? "")
        }
    }
}

/// Petite mention « hors ligne, données du … » au-dessus d'une liste en cache.
struct YouStaleNote: View {
    var body: some View {
        Label("you.stale", systemImage: "wifi.slash")
            .font(.footnote.weight(.semibold))
            .foregroundStyle(Color.fadioInk2)
            .accessibilityElement(children: .combine)
    }
}

/// Un état vide avec symbole et texte.
struct YouEmptyView: View {
    let title: LocalizedStringKey
    let message: LocalizedStringKey
    let symbol: String

    var body: some View {
        ContentUnavailableView {
            Label(title, systemImage: symbol)
        } description: {
            Text(message)
        }
    }
}

/// Une date relative courte (« il y a 2 h »).
struct YouRelativeTime: View {
    let date: Date?

    var body: some View {
        if let date {
            Text(date, format: .relative(presentation: .named))
        }
    }
}

/// Le contenu générique d'un `Loadable` liste : chargement, erreur pleine page, vide, ou contenu.
struct YouLoadableContent<Value, Content: View, Empty: View>: View {
    let state: Loadable<Value>
    let isEmpty: (Value) -> Bool
    let retry: () async -> Void
    @ViewBuilder let empty: () -> Empty
    @ViewBuilder let content: (Value, Bool) -> Content

    var body: some View {
        if let value = state.value {
            if isEmpty(value) && !state.isLoading {
                empty()
            } else {
                content(value, state.isStale)
            }
        } else if let error = state.error {
            ErrorStateView(message: error.userMessage, retry: retry)
        } else {
            LoadingStateView()
        }
    }
}

/// Les libellés des gestes dans la file (écran de synchronisation).
enum YouSyncLabel {
    static var reaction: String { String(localized: "you.sync.reaction") }
    static var comment: String { String(localized: "you.sync.comment") }
    static var post: String { String(localized: "you.sync.post") }
    static var friend: String { String(localized: "you.sync.friend") }
    static var report: String { String(localized: "you.sync.report") }
    static var notification: String { String(localized: "you.sync.notification") }
    static var objective: String { String(localized: "you.sync.objective") }
    static var share: String { String(localized: "you.sync.share") }
    static var monthGoals: String { String(localized: "you.sync.monthGoals") }
}

// MARK: Refonte (lot Profil) : lignes de liste, groupes, mentions

/// Une ligne de liste du profil : pastille d'icône, titre, sous-titre, valeur et chevron. 44 pt au moins.
struct YouRow<Detail: View>: View {
    let title: LocalizedStringKey
    var subtitle: Text?
    let symbol: String
    var color: Color = .fadioViolet
    var showsChevron = true
    @ViewBuilder var detail: () -> Detail

    var body: some View {
        HStack(spacing: FadioSpacing.s) {
            FadioIconBadge(systemName: symbol, color: color, size: 32)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.body.weight(.semibold))
                    .foregroundStyle(Color.fadioInk)
                if let subtitle {
                    subtitle
                        .font(.footnote)
                        .foregroundStyle(Color.fadioInk2)
                }
            }
            Spacer(minLength: FadioSpacing.xs)
            detail()
            if showsChevron {
                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.bold))
                    .foregroundStyle(Color.fadioInk3)
                    .accessibilityHidden(true)
            }
        }
        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
        .padding(.vertical, FadioSpacing.xxs)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

extension YouRow where Detail == EmptyView {
    init(title: LocalizedStringKey, subtitle: Text? = nil, symbol: String, color: Color = .fadioViolet, showsChevron: Bool = true) {
        self.init(title: title, subtitle: subtitle, symbol: symbol, color: color, showsChevron: showsChevron) { EmptyView() }
    }
}

/// Un groupe de lignes dans une carte, séparées par un filet.
struct YouRowGroup<Content: View>: View {
    @ViewBuilder let content: () -> Content

    var body: some View {
        FadioCard(padding: FadioSpacing.m, spacing: 0) {
            VStack(alignment: .leading, spacing: 0) {
                Group(subviews: content()) { subviews in
                    ForEach(subviews) { subview in
                        if subview.id != subviews.first?.id {
                            Divider().overlay(Color.fadioLine).padding(.leading, 44)
                        }
                        subview
                    }
                }
            }
        }
    }
}

/// Petite mention en capsule (« sur cet iPhone », « bientôt », « démo »).
struct YouTag: View {
    let text: LocalizedStringKey
    var color: Color = .fadioViolet
    var textColor: Color = .fadioVioletText

    var body: some View {
        Text(text)
            .font(.caption.weight(.bold))
            .foregroundStyle(textColor)
            .padding(.horizontal, FadioSpacing.xs)
            .padding(.vertical, FadioSpacing.xxs)
            .background(color.opacity(0.14), in: Capsule())
    }
}

/// Le texte « sur cet iPhone » avec son icône, pour les réglages gardés sur l'appareil.
struct YouOnDeviceNote: View {
    var body: some View {
        Label("you.onDevice", systemImage: "iphone")
            .font(.footnote.weight(.semibold))
            .foregroundStyle(Color.fadioInk2)
            .accessibilityElement(children: .combine)
    }
}
