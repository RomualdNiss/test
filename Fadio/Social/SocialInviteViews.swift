import SwiftUI
import FadioFeatures

/// « Ajouter un ami » : chercher d'abord, sinon envoyer son profil ou montrer son QR code. Le lien n'est jamais écrit.
struct SocialInviteView: View {
    /// Un pseudo déjà cherché (lien de profil).
    var query = ""
    @Environment(\.fadioContext) private var context
    @Environment(AppModel.self) private var app

    var body: some View {
        SocialInviteContent(model: FriendsModel(context: context, currentUserID: app.profile?.id), query: query)
    }
}

private struct SocialInviteContent: View {
    @State private var model: FriendsModel
    @State private var query: String
    @Environment(AppModel.self) private var app
    @Environment(AppRouter.self) private var router

    init(model: FriendsModel, query: String) {
        _model = State(wrappedValue: model)
        _query = State(wrappedValue: query)
    }

    private var link: URL? { SocialInvite.link(username: app.profile?.username) }
    private var isSearching: Bool { !query.trimmingCharacters(in: .whitespaces).isEmpty }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: FadioSpacing.m) {
                SocialSearchField(text: $query)
                if isSearching {
                    SocialSearchResults(model: model, query: query)
                } else {
                    intro
                    if let link {
                        SocialShareProfileButton(link: link)
                        NavigationLink(value: SocialSheet.qrCode) {
                            Label("social.qr.title", systemImage: "qrcode")
                                .frame(minHeight: 52)
                        }
                        .buttonStyle(.fadioSecondaryWide)
                    } else {
                        noUsername
                    }
                    SocialReceivedRequests(model: model)
                    SocialSentRequests(model: model)
                }
            }
            .padding(FadioSpacing.m)
        }
        .scrollDismissesKeyboard(.interactively)
        .background(.fadioBackground)
        .navigationTitle("social.invite.title")
        .navigationBarTitleDisplayMode(.inline)
        .task(id: query) {
            // Petite pause : on ne cherche pas à chaque lettre.
            try? await Task.sleep(for: .milliseconds(350))
            guard !Task.isCancelled else { return }
            await model.search(query)
        }
        .task(id: app.syncGeneration) { await model.load() }
        .youWriteErrorAlert($model.writeError)
    }

    private var intro: some View {
        FadioCard {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: FadioSpacing.s) {
                    MascotView(pose: .hello, size: 80)
                    introText.frame(minWidth: 180, alignment: .leading)
                }
                VStack(alignment: .leading, spacing: FadioSpacing.s) {
                    MascotView(pose: .hello, size: 80)
                    introText
                }
            }
        }
    }

    private var introText: some View {
        VStack(alignment: .leading, spacing: FadioSpacing.xxs) {
            Text("social.invite.headline")
                .font(.headline)
                .foregroundStyle(.fadioInk)
            Text("social.invite.message")
                .font(.subheadline)
                .foregroundStyle(.fadioInk2)
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private var noUsername: some View {
        FadioCard {
            Text("social.invite.noUsername")
                .foregroundStyle(.fadioInk2)
                .fixedSize(horizontal: false, vertical: true)
            Button("social.invite.setUsername") { router.present(.settings(.profile)) }
                .buttonStyle(.fadioSecondary)
        }
    }
}

/// « Partager mon profil » : la feuille de partage d'iOS (messages, copie…), sans montrer le lien.
struct SocialShareProfileButton: View {
    let link: URL

    var body: some View {
        ShareLink(item: link, message: Text("social.invite.shareMessage")) {
            Label("social.invite.share", systemImage: "square.and.arrow.up")
        }
        .buttonStyle(.fadioPrimary)
    }
}

/// Mon QR code, sur son propre écran : il ne s'ouvre que quand on le demande.
struct SocialQRCodeView: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        ScrollView {
            VStack(spacing: FadioSpacing.m) {
                if let link = SocialInvite.link(username: app.profile?.username), let image = SocialQRCode.image(for: link.absoluteString) {
                    FadioCard(padding: FadioSpacing.xl) {
                        VStack(spacing: FadioSpacing.m) {
                            code(image)
                            VStack(spacing: 2) {
                                YouPersonName(person: app.youMe)
                                    .font(.title2.bold())
                                    .foregroundStyle(.fadioInk)
                                if let username = app.youMe?.username {
                                    Text(verbatim: "@" + username)
                                        .font(.subheadline)
                                        .foregroundStyle(.fadioInk2)
                                }
                            }
                            .accessibilityElement(children: .combine)
                        }
                        .frame(maxWidth: .infinity)
                    }
                    Text("social.qr.message")
                        .font(.subheadline)
                        .foregroundStyle(.fadioInk2)
                        .multilineTextAlignment(.center)
                    SocialShareProfileButton(link: link)
                } else {
                    Text("social.invite.noUsername")
                        .foregroundStyle(.fadioInk2)
                }
            }
            .padding(FadioSpacing.m)
        }
        .background(.fadioBackground)
        .navigationTitle("social.qr.title")
        .navigationBarTitleDisplayMode(.inline)
    }

    /// Toujours noir sur blanc, même en sombre : un QR code clair sur foncé se scanne mal.
    private func code(_ image: UIImage) -> some View {
        Image(uiImage: image)
            .interpolation(.none)
            .resizable()
            .scaledToFit()
            .overlay {
                Image("mascot-icon")
                    .resizable()
                    .scaledToFit()
                    .frame(width: 40, height: 40)
                    .padding(4)
                    .background(Color.white, in: Circle())
            }
            .frame(maxWidth: 240)
            .padding(FadioSpacing.s)
            .background(Color.white, in: RoundedRectangle(cornerRadius: FadioRadius.control, style: .continuous))
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text("social.qr.label"))
            .accessibilityAddTraits(.isImage)
    }
}
