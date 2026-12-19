import SwiftUI
import FadioFeatures

/// L'onglet Aujourd'hui : la carte Maintenant, l'anneau, le fil de la journée, les amis.
struct TodayTabView: View {
    @Environment(TodayModel.self) private var today
    @Environment(AppModel.self) private var app
    @Environment(AppRouter.self) private var router

    var body: some View {
        @Bindable var navigation = router
        content
            .background(.fadioBackground)
            .navigationTitle(Text(verbatim: TodayText.dayTitle(today.day, context: today.context)))
            .navigationBarTitleDisplayMode(.large)
            .toolbar { toolbar }
            .navigationDestination(isPresented: $navigation.isProfileShown) { YouScreen() }
            .task(id: app.syncGeneration) { await today.load() }
            .refreshable { await today.load() }
    }

    /// Le navigateur de jours reste visible pendant le chargement et en cas d'erreur :
    /// un jour passé sans cache hors ligne ne doit pas bloquer le retour à aujourd'hui.
    private var content: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 16) {
                DayNavigator()
                if today.summary.value == nil, let error = today.summary.error {
                    ErrorStateView(message: error.userMessage) { await today.load() }
                        .frame(minHeight: 320)
                } else if today.summary.value == nil {
                    LoadingStateView()
                        .frame(minHeight: 320)
                } else {
                    if today.summary.isStale {
                        StaleNotice()
                    }
                    if let now = today.now {
                        NowCard(item: now)
                    }
                    if let ring = today.ring {
                        EnergyRingCard(ring: ring)
                    }
                    DayFeedSection()
                    if today.isToday {
                        FriendsFeedSection(limit: 3)
                    }
                }
            }
            .padding(.horizontal)
            .padding(.bottom, 24)
        }
    }

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        ToolbarItem(placement: .topBarLeading) {
            Button {
                router.showProfile()
            } label: {
                ProfileAvatar(profile: app.profile)
            }
            .accessibilityLabel(Text("today.profile"))
        }
        ToolbarItem(placement: .primaryAction) {
            Menu {
                Button {
                    router.present(.nutrition(.logMeal(day: today.day, slotKey: nil, query: nil)))
                } label: { Label("today.add.meal", systemImage: "fork.knife") }
                Button {
                    router.present(.today(.water(day: today.day)))
                } label: { Label("today.add.water", systemImage: "drop.fill") }
                Button {
                    router.present(.today(.weight(day: today.day)))
                } label: { Label("today.add.weight", systemImage: "scalemass") }
                Button {
                    router.present(.today(.recovery(day: today.day)))
                } label: { Label("today.add.recovery", systemImage: "bed.double") }
                Divider()
                Button {
                    router.present(.today(.dataQuality))
                } label: { Label("today.menu.dataQuality", systemImage: "checkmark.shield") }
                Button {
                    router.present(.today(.insight(periodStart: nil)))
                } label: { Label("today.menu.insights", systemImage: "text.bubble") }
            } label: {
                Image(systemName: "plus.circle.fill")
                    .font(.title3)
                    .frame(minWidth: 44, minHeight: 44)
            }
            .accessibilityLabel(Text("today.add"))
        }
    }
}

/// L'avatar en haut d'Aujourd'hui : la photo de profil, sinon les initiales sur le dégradé Fadio.
private struct ProfileAvatar: View {
    let profile: UserProfile?
    @ScaledMetric(relativeTo: .body) private var size = 34

    var body: some View {
        Group {
            if let string = profile?.avatarUrl, let url = URL(string: string) {
                AsyncImage(url: url) { image in
                    image.resizable().scaledToFill()
                } placeholder: {
                    initials
                }
            } else {
                initials
            }
        }
        .frame(width: size, height: size)
        .clipShape(Circle())
        .frame(minWidth: 44, minHeight: 44)
    }

    private var initials: some View {
        ZStack {
            Circle().fill(LinearGradient.fadio)
            Text(verbatim: Self.initials(of: profile))
                .font(.subheadline.weight(.bold))
                .foregroundStyle(.white)
        }
    }

    static func initials(of profile: UserProfile?) -> String {
        let name = profile?.firstName ?? profile?.displayName ?? profile?.username ?? ""
        return name.first.map { String($0).uppercased() } ?? "·"
    }
}

/// Jour précédent / suivant, retour à aujourd'hui.
private struct DayNavigator: View {
    @Environment(TodayModel.self) private var today

    var body: some View {
        HStack {
            Button {
                Task { await today.previousDay() }
            } label: {
                Image(systemName: "chevron.left")
                    .frame(minWidth: 44, minHeight: 44)
            }
            .accessibilityLabel(Text("today.nav.previous"))

            Spacer()

            VStack(spacing: 2) {
                // La date du jour affiché, dans le fuseau du profil.
                Text(verbatim: TodayText.format(today.day, context: today.context,
                                                .dateTime.weekday(.wide).day().month(.wide)))
                    .font(.headline)
                    .multilineTextAlignment(.center)
                if !today.isToday {
                    Button("today.nav.backToToday") {
                        Task { await today.goToToday() }
                    }
                    .font(.subheadline.weight(.semibold))
                    .frame(minHeight: 44)
                }
            }

            Spacer()

            Button {
                Task { await today.nextDay() }
            } label: {
                Image(systemName: "chevron.right")
                    .frame(minWidth: 44, minHeight: 44)
            }
            .disabled(!today.canGoForward)
            .accessibilityLabel(Text("today.nav.next"))
        }
        .font(.body.weight(.semibold))
    }
}

/// Valeurs du cache : le réseau manque, ce qu'on note partira tout seul.
struct StaleNotice: View {
    var body: some View {
        Label("today.stale", systemImage: "icloud.slash")
            .font(.footnote)
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(12)
            .background(Color("Surface"), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .accessibilityElement(children: .combine)
    }
}

/// Une carte du domaine (fond, coins, marges communs).
struct TodayCard<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 12) { content }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(16)
            .background(Color("Surface"), in: RoundedRectangle(cornerRadius: FadioRadius.card, style: .continuous))
            .fadioShadow()
    }
}
