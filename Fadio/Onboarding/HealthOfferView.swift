import SwiftUI
import FadioFeatures

/// Avant l'accueil : propose de relier Santé, une seule fois par compte sur cet iPhone. Un nouveau compte y a déjà
/// répondu pendant l'inscription ; un compte existant le voit à la première ouverture qui suit la mise à jour.
struct HealthOfferGate<Content: View>: View {
    @State private var offer: HealthOffer?
    private let content: Content

    init(app: AppModel, @ViewBuilder content: () -> Content) {
        self.content = content()
        _offer = State(initialValue: HealthOfferMemory.offer(for: app))
    }

    var body: some View {
        if let offer {
            HealthOfferView(offer: offer) {
                withAnimation(.default) { self.offer = nil }
            }
            .fontDesign(.rounded)
            .transition(.opacity)
        } else {
            content
        }
    }
}

/// Se souvient, par compte, que la question a été posée.
@MainActor
enum HealthOfferMemory {
    /// L'identifiant du compte est dans la clé : effacer le compte l'oublie aussi.
    private static func key(_ userID: String) -> String { "healthOffered-\(userID)" }

    static func offer(for app: AppModel) -> HealthOffer? {
        guard !app.isDemo, let userID = app.userID, let profile = app.profile else { return nil }
        HealthSyncHub.controller.configure(userID: profile.id)
        HealthWorkoutsHub.controller.configure(userID: userID)
        return HealthOffer(isAvailable: HealthSyncHub.controller.isAvailable,
                           wasOffered: UserDefaults.standard.bool(forKey: key(userID)),
                           importsMeasures: HealthSyncHub.controller.isEnabled,
                           exportsWorkouts: HealthWorkoutsHub.controller.isEnabled)
    }

    static func setOffered(_ userID: String?) {
        if let userID { UserDefaults.standard.set(true, forKey: key(userID)) }
    }
}

private struct HealthOfferView: View {
    let offer: HealthOffer
    let onDone: () -> Void
    @Environment(AppModel.self) private var app
    @State private var importsMeasures: Bool
    @State private var exportsWorkouts: Bool
    @State private var isAsking = false
    @ScaledMetric(relativeTo: .largeTitle) private var mascotSize: CGFloat = 150

    init(offer: HealthOffer, onDone: @escaping () -> Void) {
        self.offer = offer
        self.onDone = onDone
        _importsMeasures = State(initialValue: offer.asksMeasures)
        _exportsWorkouts = State(initialValue: offer.asksWorkouts)
    }

    var body: some View {
        ScrollView {
            VStack(spacing: FadioSpacing.m) {
                MascotView(pose: .thumbs, size: min(mascotSize, 200))
                    .padding(.top, FadioSpacing.xl)
                Text("onboarding.health.title")
                    .font(.largeTitle.weight(.black))
                    .foregroundStyle(Color.fadioInk)
                    .multilineTextAlignment(.center)
                    .accessibilityAddTraits(.isHeader)
                Text("onboarding.health.body")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(Color.fadioInk2)
                    .multilineTextAlignment(.center)
                FadioCard {
                    if offer.asksWorkouts {
                        HealthToggle(title: "onboarding.health.workouts", detail: "onboarding.health.workouts.detail", symbol: "dumbbell.fill",
                                     isOn: $exportsWorkouts)
                    }
                    if offer.asksWorkouts && offer.asksMeasures { Divider().overlay(Color.fadioLine) }
                    if offer.asksMeasures {
                        HealthToggle(title: "onboarding.health.measures", detail: "onboarding.health.measures.detail", symbol: "figure.walk",
                                     isOn: $importsMeasures)
                    }
                }
                .disabled(isAsking)
            }
            .frame(maxWidth: .infinity)
            .padding(.horizontal, FadioSpacing.l)
            .padding(.bottom, FadioSpacing.m)
        }
        .scrollBounceBehavior(.basedOnSize)
        .background(Color.fadioBackground.ignoresSafeArea())
        .safeAreaInset(edge: .bottom) {
            VStack(spacing: FadioSpacing.xs) {
                Button("onboarding.health.connect") { Task { await connect() } }
                    .buttonStyle(.fadioPrimary)
                    .disabled(isAsking || !(importsMeasures || exportsWorkouts))
                    .accessibilityIdentifier("onboarding.health.connect")
                Button("onboarding.health.later", action: finish)
                    .buttonStyle(.fadioSecondaryWide)
                    .disabled(isAsking)
                    .accessibilityIdentifier("onboarding.health.later")
            }
            .padding(.horizontal, FadioSpacing.l)
            .padding(.vertical, FadioSpacing.xs)
            .background(Color.fadioBackground)
        }
    }

    /// Une seule fenêtre d'Apple pour tout, puis l'app s'ouvre : la première synchro se fait derrière.
    private func connect() async {
        guard !isAsking else { return }
        isAsking = true
        let measures = importsMeasures, workouts = exportsWorkouts, app = app
        await HealthAccess.request(measures: measures, workouts: workouts)
        HealthAccess.activate(measures: measures, workouts: workouts, app: app)
        finish()
    }

    private func finish() {
        HealthOfferMemory.setOffered(app.userID)
        onDone()
    }
}

/// Un interrupteur de Santé : icône, titre, précision.
struct HealthToggle: View {
    let title: LocalizedStringKey
    let detail: LocalizedStringKey
    let symbol: String
    @Binding var isOn: Bool

    var body: some View {
        Toggle(isOn: $isOn) {
            HStack(spacing: FadioSpacing.s) {
                FadioIconBadge(systemName: symbol, color: .fadioCoral, size: 32)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.headline)
                        .foregroundStyle(Color.fadioInk)
                    Text(detail)
                        .font(.footnote)
                        .foregroundStyle(Color.fadioInk2)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .tint(Color.fadioViolet)
    }
}
