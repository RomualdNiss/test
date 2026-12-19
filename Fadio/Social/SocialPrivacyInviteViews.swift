import SwiftUI
import UIKit
import FadioFeatures

// Confidentialité, invitation et séance partagée (lot Social).

/// « Ce que voient tes amis » : ce que l'API fait vraiment de chaque donnée. Seule la visibilité du profil se règle,
/// dans Réglages › Profil (route existante, pas de doublon ici).
struct SocialPrivacyView: View {
    @Environment(AppModel.self) private var app
    @Environment(AppRouter.self) private var router

    var body: some View {
        List {
            Section {
                Text("social.privacy.intro")
                    .font(.subheadline)
                    .foregroundStyle(.fadioInk2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Section {
                ForEach(SocialPrivacy.lines(profileVisibility: app.profile?.socialVisibilityValue)) { line in
                    HStack(alignment: .top, spacing: FadioSpacing.s) {
                        FadioIconBadge(systemName: SocialPrivacyText.icon(line.kind), color: SocialPrivacyText.color(line.audience), size: 32)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(SocialPrivacyText.kind(line.kind))
                                .font(.body.weight(.semibold))
                                .foregroundStyle(.fadioInk)
                            Text(SocialPrivacyText.audience(line.audience))
                                .font(.subheadline)
                                .foregroundStyle(.fadioInk2)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        Spacer(minLength: 0)
                        Image(systemName: SocialPrivacyText.lockIcon(line.audience))
                            .foregroundStyle(.fadioInk3)
                            .accessibilityHidden(true)
                    }
                    .frame(minHeight: 44)
                    .accessibilityElement(children: .combine)
                }
            } footer: {
                Text("social.privacy.footer")
            }
            Section {
                Button {
                    router.present(.settings(.profile))
                } label: {
                    Label("social.privacy.change", systemImage: "person.crop.circle")
                        .frame(minHeight: 44)
                }
            }
        }
        .scrollContentBackground(.hidden)
        .background(.fadioBackground)
        .navigationTitle("social.privacy.title")
    }
}

enum SocialPrivacyText {
    static func kind(_ kind: SocialDataKind) -> LocalizedStringKey {
        switch kind {
        case .profile: return "social.privacy.kind.profile"
        case .workouts: return "social.privacy.kind.workouts"
        case .records: return "social.privacy.kind.records"
        case .leaderboard: return "social.privacy.kind.leaderboard"
        case .runs: return "social.privacy.kind.runs"
        case .weight: return "social.privacy.kind.weight"
        case .nutrition: return "social.privacy.kind.nutrition"
        }
    }

    static func audience(_ audience: SocialAudience) -> LocalizedStringKey {
        switch audience {
        case .everyone: return "social.privacy.audience.everyone"
        case .friends: return "social.privacy.audience.friends"
        case .onlyMe: return "social.privacy.audience.onlyMe"
        case .whenShared: return "social.privacy.audience.whenShared"
        case .never: return "social.privacy.audience.never"
        case .notAvailable: return "social.privacy.audience.notAvailable"
        }
    }

    static func icon(_ kind: SocialDataKind) -> String {
        switch kind {
        case .profile: return "person.fill"
        case .workouts: return "dumbbell.fill"
        case .records: return "trophy.fill"
        case .leaderboard: return "chart.bar.fill"
        case .runs: return "figure.run"
        case .weight: return "scalemass.fill"
        case .nutrition: return "fork.knife"
        }
    }

    static func lockIcon(_ audience: SocialAudience) -> String {
        switch audience {
        case .everyone: return "globe"
        case .friends, .whenShared: return "person.2.fill"
        case .onlyMe, .never: return "lock.fill"
        case .notAvailable: return "clock"
        }
    }

    static func color(_ audience: SocialAudience) -> Color {
        switch audience {
        case .everyone, .friends, .whenShared: return .fadioViolet
        case .onlyMe, .never: return .fadioSuccess
        case .notAvailable: return .fadioSky
        }
    }
}

/// Inviter des amis : le lien du web (copie, partage, QR code), un pseudo, la recherche.
struct SocialInviteView: View {
    @Environment(\.fadioContext) private var context
    @Environment(AppModel.self) private var app

    var body: some View {
        SocialInviteContent(model: FriendsModel(context: context, currentUserID: app.profile?.id),
                            username: app.profile?.username)
    }
}

private struct SocialInviteContent: View {
    @State private var model: FriendsModel
    let username: String?
    @State private var pseudo = ""
    @State private var copied = false
    @State private var sent = false
    @Environment(AppRouter.self) private var router

    init(model: FriendsModel, username: String?) {
        _model = State(wrappedValue: model)
        self.username = username
    }

    private var link: URL? { SocialInvite.link(username: username) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: FadioSpacing.m) {
                FadioCard {
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: FadioSpacing.s) {
                            MascotView(pose: .hello, size: 80)
                            intro
                        }
                        VStack(alignment: .leading, spacing: FadioSpacing.s) {
                            MascotView(pose: .hello, size: 80)
                            intro
                        }
                    }
                }
                if let link {
                    linkCard(link)
                    qrCard(link)
                } else {
                    FadioCard {
                        Text("social.invite.noUsername")
                            .foregroundStyle(.fadioInk2)
                            .fixedSize(horizontal: false, vertical: true)
                        Button("social.invite.setUsername") { router.present(.settings(.profile)) }
                            .buttonStyle(.fadioSecondary)
                    }
                }
                byUsername
                Button {
                    router.present(.you(.friends))
                } label: {
                    Label("you.feed.findFriends", systemImage: "magnifyingglass")
                }
                .buttonStyle(.fadioSecondaryWide)
            }
            .padding(FadioSpacing.m)
        }
        .background(.fadioBackground)
        .navigationTitle("social.invite.title")
        .youWriteErrorAlert($model.writeError)
    }

    private var intro: some View {
        VStack(alignment: .leading, spacing: FadioSpacing.xxs) {
            Text("social.invite.headline")
                .font(.headline)
                .foregroundStyle(.fadioInk)
            Text("social.invite.message")
                .font(.subheadline)
                .foregroundStyle(.fadioInk2)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func linkCard(_ link: URL) -> some View {
        FadioCard {
            Text(verbatim: link.absoluteString)
                .font(.footnote.monospaced())
                .foregroundStyle(.fadioInk)
                .lineLimit(2)
                .textSelection(.enabled)
            ViewThatFits(in: .horizontal) {
                HStack(spacing: FadioSpacing.xs) {
                    copyButton(link)
                    shareButton(link)
                }
                VStack(alignment: .leading, spacing: FadioSpacing.xs) {
                    copyButton(link)
                    shareButton(link)
                }
            }
        }
    }

    private func copyButton(_ link: URL) -> some View {
        Button {
            UIPasteboard.general.url = link
            copied = true
            Haptics.success()
        } label: {
            Label(copied ? LocalizedStringKey("social.invite.copied") : LocalizedStringKey("social.invite.copy"),
                  systemImage: copyIcon)
        }
        .buttonStyle(.fadioSecondary)
    }

    private var copyIcon: String { copied ? "checkmark" : "doc.on.doc" }

    private func shareButton(_ link: URL) -> some View {
        ShareLink(item: link, message: Text("social.invite.shareMessage")) {
            Label("social.invite.share", systemImage: "square.and.arrow.up")
        }
        .buttonStyle(.fadioSecondary)
    }

    @ViewBuilder
    private func qrCard(_ link: URL) -> some View {
        if let image = SocialQRCode.image(for: link.absoluteString) {
            FadioCard {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: FadioSpacing.m) {
                        qrImage(image)
                        qrText
                    }
                    VStack(alignment: .leading, spacing: FadioSpacing.s) {
                        qrImage(image)
                        qrText
                    }
                }
            }
        }
    }

    private func qrImage(_ image: UIImage) -> some View {
        Image(uiImage: image)
            .interpolation(.none)
            .resizable()
            .scaledToFit()
            .frame(width: 140, height: 140)
            .padding(FadioSpacing.xs)
            .background(Color.white, in: RoundedRectangle(cornerRadius: FadioRadius.control, style: .continuous))
            .accessibilityLabel(Text("social.invite.qr"))
    }

    private var qrText: some View {
        VStack(alignment: .leading, spacing: FadioSpacing.xxs) {
            Text("social.invite.qr.title")
                .font(.headline)
                .foregroundStyle(.fadioInk)
            Text("social.invite.qr.message")
                .font(.subheadline)
                .foregroundStyle(.fadioInk2)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var byUsername: some View {
        FadioCard {
            Text("social.invite.byUsername")
                .font(.headline)
                .foregroundStyle(.fadioInk)
            HStack(spacing: FadioSpacing.xs) {
                TextField("social.invite.username.placeholder", text: $pseudo)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .textFieldStyle(.roundedBorder)
                    .submitLabel(.send)
                    .onSubmit { send() }
                Button("social.invite.send") { send() }
                    .buttonStyle(.fadioSecondary)
                    .disabled(SocialInvite.handle(pseudo) == nil)
            }
            if sent {
                Label("you.friends.sending", systemImage: "paperplane.fill")
                    .font(.footnote)
                    .foregroundStyle(.fadioSuccessText)
            }
        }
    }

    private func send() {
        guard let handle = SocialInvite.handle(pseudo) else { return }
        let label = YouSyncLabel.friend
        Task {
            await model.invite(username: handle, label: label)
            if model.writeError == nil {
                pseudo = ""
                sent = true
                Haptics.success()
            }
        }
    }
}

/// La séance complète d'une publication (lecture seule).
struct SocialSharedWorkoutView: View {
    let postID: String
    @Environment(\.fadioContext) private var context

    var body: some View {
        SocialSharedWorkoutContent(model: SharedWorkoutDetailModel(postID: postID, context: context))
    }
}

private struct SocialSharedWorkoutContent: View {
    @State private var model: SharedWorkoutDetailModel

    init(model: SharedWorkoutDetailModel) {
        _model = State(wrappedValue: model)
    }

    var body: some View {
        YouLoadableContent(state: model.state, isEmpty: { $0.exercises.isEmpty }, retry: { await model.load() }) {
            YouEmptyView(title: "social.workout.empty.title", message: "social.workout.empty.message", symbol: "dumbbell")
        } content: { detail, stale in
            List {
                if stale { YouStaleNote() }
                if let duration = detail.durationSec, duration > 0 {
                    LabeledContent("social.stat.duration") {
                        Text(verbatim: SocialFormat.duration(duration))
                    }
                }
                ForEach(detail.exercises.indices, id: \.self) { index in
                    let exercise = detail.exercises[index]
                    Section {
                        ForEach(exercise.sets.indices, id: \.self) { setIndex in
                            setRow(exercise.sets[setIndex], number: setIndex + 1)
                        }
                    } header: {
                        Text(verbatim: exercise.name ?? "")
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(.fadioBackground)
        }
        .navigationTitle(Text(verbatim: model.state.value?.name ?? ""))
        .navigationBarTitleDisplayMode(.inline)
        .task { await model.load() }
    }

    private func setRow(_ set: SharedWorkoutDetail.WorkoutSet, number: Int) -> some View {
        let isWarmup = set.setType?.lowercased() == WorkoutSetType.warmup.rawValue
        return HStack {
            Text(verbatim: "\(number)")
                .font(.subheadline.monospacedDigit())
                .foregroundStyle(.fadioInk2)
                .frame(minWidth: 24, alignment: .leading)
            if isWarmup {
                Text("social.workout.warmup")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(.fadioInk2)
            }
            Spacer()
            Text(verbatim: SocialSetText.value(set))
                .font(.body.monospacedDigit())
                .foregroundStyle(isWarmup ? Color.fadioInk2 : Color.fadioInk)
        }
        .frame(minHeight: 44)
        .accessibilityElement(children: .combine)
    }
}

enum SocialSetText {
    /// « 95 kg × 5 », « 1 min », « 2,5 km » : valeurs seulement.
    static func value(_ set: SharedWorkoutDetail.WorkoutSet) -> String {
        var parts: [String] = []
        if let weight = set.weightKg, weight > 0 {
            if let reps = set.reps, reps > 0 {
                parts.append("\(Format.kg(weight)) × \(SocialFormat.number(reps))")
            } else {
                parts.append(Format.kg(weight))
            }
        } else if let reps = set.reps, reps > 0 {
            parts.append("× \(SocialFormat.number(reps))")
        }
        if let distance = set.distanceKm, distance > 0 { parts.append(SocialFormat.km(distance)) }
        if let duration = set.durationSec, duration > 0 { parts.append(SocialFormat.duration(duration)) }
        return parts.isEmpty ? "–" : parts.joined(separator: " · ")
    }
}
