import SwiftUI
import FadioFeatures

// Les personnes : chercher, demander, accepter. Mêmes lignes dans « Ajouter un ami » et dans « Amis ».

/// Le champ de recherche de personnes, toujours en haut de l'écran.
struct SocialSearchField: View {
    @Binding var text: String

    var body: some View {
        HStack(spacing: FadioSpacing.xs) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(.fadioVioletText)
                .accessibilityHidden(true)
            TextField("social.search.prompt", text: $text)
                .foregroundStyle(.fadioInk)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .submitLabel(.search)
                .accessibilityIdentifier("social.search.field")
            if !text.isEmpty {
                Button {
                    text = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(.fadioInk3)
                        .frame(minWidth: 32, minHeight: 44)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text("bar.clear"))
            }
        }
        .padding(.horizontal, FadioSpacing.m)
        .frame(minHeight: 48)
        .background(Color.fadioSurface, in: Capsule())
        .overlay(Capsule().strokeBorder(Color.fadioLine, lineWidth: 1))
    }
}

/// Une personne : un appui sur son nom ouvre son profil, l'action reste à droite.
struct SocialPersonRow<Detail: View, Trailing: View>: View {
    let person: PersonRow?
    var query = ""
    @ViewBuilder var detail: () -> Detail
    @ViewBuilder var trailing: () -> Trailing
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: FadioSpacing.xxs))
            : AnyLayout(HStackLayout(spacing: FadioSpacing.xs))
        layout {
            if let person, !person.id.hasPrefix(Self.pendingPrefix) {
                NavigationLink(value: YouSheet.profile(userId: person.id)) { identity }
                    .buttonStyle(.plain)
                    .accessibilityHint(Text("you.post.authorHint"))
            } else {
                identity
            }
            trailing()
        }
        .padding(.vertical, FadioSpacing.xxs)
    }

    /// Une invitation pas encore envoyée n'a que son pseudo : pas de profil à ouvrir.
    static var pendingPrefix: String { "invite-" }

    private var identity: some View {
        HStack(spacing: FadioSpacing.s) {
            YouAvatar(person: person, size: 44)
            VStack(alignment: .leading, spacing: 2) {
                Group {
                    if let name = person?.name {
                        Text(SearchHighlight.text(name, query: query))
                    } else {
                        YouPersonName(person: person)
                    }
                }
                .font(.body.weight(.semibold))
                .foregroundStyle(.fadioInk)
                if let username = person?.username, person?.name != nil {
                    Text(SearchHighlight.text("@" + username, query: query))
                        .font(.subheadline)
                        .foregroundStyle(.fadioInk2)
                }
                detail()
                    .font(.subheadline)
                    .foregroundStyle(.fadioInk2)
            }
            .lineLimit(2)
            Spacer(minLength: 0)
        }
        .frame(minHeight: 52)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

extension SocialPersonRow where Detail == EmptyView {
    init(person: PersonRow?, query: String = "", @ViewBuilder trailing: @escaping () -> Trailing) {
        self.init(person: person, query: query, detail: { EmptyView() }, trailing: trailing)
    }
}

/// Les personnes trouvées : combien, qui, et ce qu'on peut faire avec chacune.
struct SocialSearchResults: View {
    let model: FriendsModel
    let query: String

    private var text: String { FriendsModel.searchText(query) }

    var body: some View {
        switch model.searchResults {
        case .idle:
            note("you.friends.search.hint")
        case .loading(.none):
            ProgressView()
                .frame(maxWidth: .infinity, minHeight: 80)
                .accessibilityLabel(Text("state.loading"))
        case .failed(let error, .none):
            FadioCard {
                Text(verbatim: error.userMessage)
                    .foregroundStyle(.fadioInk2)
                Button("action.retry") { Task { await model.search(query) } }
                    .buttonStyle(.fadioSecondary)
            }
        default:
            let people = model.searchResults.value ?? []
            if people.isEmpty {
                note("you.friends.search.none")
            } else {
                VStack(alignment: .leading, spacing: FadioSpacing.xs) {
                    SocialPeopleTitle(title: Text("social.search.count \(people.count)"))
                    FadioCard(spacing: 0) {
                        ForEach(people) { person in
                            if person.id != people.first?.id { Divider() }
                            SocialPersonRow(person: person, query: text) { action(person) }
                        }
                    }
                    note("social.search.openHint")
                }
            }
        }
    }

    private func note(_ key: LocalizedStringKey) -> some View {
        Text(key)
            .font(.subheadline)
            .foregroundStyle(.fadioInk2)
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity, minHeight: 44)
    }

    @ViewBuilder
    private func action(_ person: PersonRow) -> some View {
        let state = model.value
        switch state.relation(to: person) {
        case .friend:
            Text("social.relation.friend").fadioPill(.quiet)
        case .requestSent:
            Text("social.relation.sent").fadioPill(.quiet)
        case .requestReceived:
            if let request = state.received.first(where: { $0.person?.id == person.id }) {
                Button("you.friends.accept") {
                    Haptics.success()
                    Task { await model.accept(request, label: YouSyncLabel.friend) }
                }
                .buttonStyle(.fadioPillFilled)
            }
        case .none:
            Button("you.friends.add") {
                Haptics.success()
                Task { await model.invite(person, label: YouSyncLabel.friend) }
            }
            .buttonStyle(.fadioPillFilled)
            .disabled(person.username == nil)
        }
    }
}

/// Un petit titre au-dessus d'une carte.
struct SocialPeopleTitle: View {
    let title: Text

    var body: some View {
        title
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(.fadioInk2)
            .padding(.leading, FadioSpacing.xxs)
            .accessibilityAddTraits(.isHeader)
    }
}

/// Les demandes que j'ai reçues : accepter, ou refuser sans bruit.
struct SocialReceivedRequests: View {
    let model: FriendsModel

    var body: some View {
        let received = model.value.received
        if !received.isEmpty {
            VStack(alignment: .leading, spacing: FadioSpacing.xs) {
                SocialPeopleTitle(title: Text("you.friends.received"))
                FadioCard(spacing: 0) {
                    ForEach(received) { request in
                        if request.id != received.first?.id { Divider() }
                        SocialPersonRow(person: request.person) {
                            HStack(spacing: FadioSpacing.xxs) {
                                Button {
                                    Task { await model.decline(request, label: YouSyncLabel.friend) }
                                } label: {
                                    Image(systemName: "xmark")
                                        .font(.footnote.weight(.bold))
                                        .foregroundStyle(.fadioInk2)
                                        .frame(width: 44, height: 44)
                                        .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel(Text("you.friends.decline"))
                                Button("you.friends.accept") {
                                    Haptics.success()
                                    Task { await model.accept(request, label: YouSyncLabel.friend) }
                                }
                                .buttonStyle(.fadioPillFilled)
                            }
                        }
                    }
                }
            }
        }
    }
}

/// Les demandes que j'ai envoyées : depuis quand, et « Relancer » quand le serveur l'accepte.
struct SocialSentRequests: View {
    let model: FriendsModel

    var body: some View {
        let state = model.value
        if !state.sent.isEmpty || !state.pendingInvites.isEmpty {
            VStack(alignment: .leading, spacing: FadioSpacing.xs) {
                SocialPeopleTitle(title: Text("you.friends.sent"))
                FadioCard(spacing: 0) {
                    ForEach(state.sent) { request in
                        if request.id != state.sent.first?.id { Divider() }
                        SocialPersonRow(person: request.person) {
                            if let date = request.createdAt {
                                Text("social.request.sent \(date, format: .relative(presentation: .named))")
                            } else {
                                Text("you.friends.waiting")
                            }
                        } trailing: {
                            if request.canRemind {
                                Button("social.request.remind") {
                                    Haptics.success()
                                    Task { await model.remind(request, label: YouSyncLabel.friend) }
                                }
                                .buttonStyle(.fadioPill)
                            }
                        }
                    }
                    ForEach(state.pendingInvites, id: \.self) { username in
                        if !state.sent.isEmpty || username != state.pendingInvites.first { Divider() }
                        SocialPersonRow(person: PersonRow(id: SocialPersonRow<Text, EmptyView>.pendingPrefix + username, username: username)) {
                            Text("you.friends.sending")
                        } trailing: {
                            EmptyView()
                        }
                    }
                }
            }
        }
    }
}
