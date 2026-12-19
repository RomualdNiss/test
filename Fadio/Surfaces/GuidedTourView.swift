import SwiftUI
import FadioFeatures

/// Ce que l'iPhone retient pour les surfaces (visite guidée vue, dernier format d'image partagée).
final class SurfacesMemory: SurfacesMemoryStoring, @unchecked Sendable {
    static let shared = SurfacesMemory(defaults: .standard)

    private let defaults: UserDefaults

    init(defaults: UserDefaults) {
        self.defaults = defaults
    }

    func string(for key: String) -> String? {
        defaults.string(forKey: key)
    }

    func setString(_ value: String?, for key: String) {
        if let value {
            defaults.set(value, forKey: key)
        } else {
            defaults.removeObject(forKey: key)
        }
    }
}

/// La visite guidée de l'app (une instance) : l'onboarding la programme, `SurfacesDomain` la montre,
/// et le profil peut la relancer (`GuidedTourCenter.tour.replay()`).
@MainActor
enum GuidedTourCenter {
    static let tour = GuidedTour(store: SurfacesMemory.shared)
}

/// La carte de la visite, posée au-dessus de l'app : fond assombri, mascotte, texte, « Passer » et « Suivant ».
struct GuidedTourOverlay: View {
    let tour: GuidedTour
    let step: GuidedTourStep
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AccessibilityFocusState private var focused: Bool

    var body: some View {
        ZStack(alignment: step.isNearBottom ? .bottom : .top) {
            Color.black.opacity(0.5)
                .ignoresSafeArea()
                .accessibilityHidden(true)
            card
                .padding(.horizontal, FadioSpacing.m)
                // En bas, la carte reste au-dessus de la barre d'onglets et de l'accessoire qu'elle montre.
                .padding(.top, step.isNearBottom ? 0 : 72)
                .padding(.bottom, step.isNearBottom ? 132 : 0)
                .id(step)
                .transition(transition)
        }
        .accessibilityAddTraits(.isModal)
        .onAppear { focused = true }
        .onChange(of: step) { _, _ in focused = true }
    }

    private var transition: AnyTransition {
        if reduceMotion { return AnyTransition.opacity }
        return AnyTransition.move(edge: step.isNearBottom ? .bottom : .top).combined(with: AnyTransition.opacity)
    }

    private var card: some View {
        VStack(alignment: .leading, spacing: FadioSpacing.s) {
            HStack(alignment: .top, spacing: FadioSpacing.s) {
                MascotView(pose: MascotPose(rawValue: step.mascotName) ?? .tip, size: 64)
                VStack(alignment: .leading, spacing: FadioSpacing.xxs) {
                    Text(titleKey)
                        .font(.headline.weight(.heavy))
                        .foregroundStyle(.fadioInk)
                        .accessibilityAddTraits(.isHeader)
                        .accessibilityFocused($focused)
                    Text(bodyKey)
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(.fadioInk2)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            HStack(spacing: FadioSpacing.xs) {
                dots
                Spacer(minLength: FadioSpacing.xs)
            }
            ViewThatFits(in: .horizontal) {
                HStack(spacing: FadioSpacing.xs) { buttons }
                VStack(spacing: FadioSpacing.xs) { buttons }
            }
        }
        .padding(FadioSpacing.m)
        .background(Color.fadioSurface, in: RoundedRectangle(cornerRadius: FadioRadius.card, style: .continuous))
        .fadioShadow(2)
    }

    private var dots: some View {
        HStack(spacing: 6) {
            ForEach(GuidedTour.steps, id: \.self) { item in
                Capsule()
                    .fill(item == step ? Color.fadioViolet : Color.fadioTrack)
                    .frame(width: item == step ? 18 : 6, height: 6)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("surfaces.tour.progress \(tour.index + 1) \(tour.count)"))
    }

    @ViewBuilder
    private var buttons: some View {
        Button {
            withAnimation(reduceMotion ? nil : FadioMotion.smooth) { tour.finish() }
        } label: {
            Text("surfaces.tour.skip")
        }
        .buttonStyle(.fadioSecondary)
        Button {
            Haptics.selection()
            withAnimation(reduceMotion ? nil : FadioMotion.smooth) { tour.next() }
        } label: {
            Text(tour.isLastStep ? LocalizedStringKey("surfaces.tour.done") : LocalizedStringKey("surfaces.tour.next"))
                .frame(maxWidth: .infinity)
        }
        .buttonStyle(.fadioPrimary)
    }

    private var titleKey: LocalizedStringKey {
        switch step {
        case .goals: return "surfaces.tour.goals.title"
        case .actions: return "surfaces.tour.actions.title"
        case .tabs: return "surfaces.tour.tabs.title"
        case .profile: return "surfaces.tour.profile.title"
        }
    }

    private var bodyKey: LocalizedStringKey {
        switch step {
        case .goals: return "surfaces.tour.goals.body"
        case .actions: return "surfaces.tour.actions.body"
        case .tabs: return "surfaces.tour.tabs.body"
        case .profile: return "surfaces.tour.profile.body"
        }
    }
}
