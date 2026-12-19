import SwiftUI
import FadioFeatures

/// Une célébration plein écran : un badge ou un niveau débloqué. Animation douce, coupée si Reduce Motion.
struct CelebrationView: View {
    let id: String
    @Environment(CelebrationCenter.self) private var center: CelebrationCenter?
    @Environment(AppRouter.self) private var router
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ScaledMetric(relativeTo: .largeTitle) private var medalSize = 120
    @State private var appeared = false

    var body: some View {
        let unlock = center?.unlock(id: id)
        VStack(spacing: 24) {
            Spacer()
            ZStack(alignment: .bottomTrailing) {
                MascotView(pose: .celebrate, size: medalSize * 1.4)
                ZStack {
                    Circle()
                        .fill(LinearGradient.fadio)
                        .frame(width: medalSize * 0.45, height: medalSize * 0.45)
                    Image(systemName: "rosette")
                        .font(.system(size: medalSize * 0.22, weight: .bold))
                        .foregroundStyle(.white)
                }
            }
            .scaleEffect(appeared || reduceMotion ? 1 : 0.6)
            .opacity(appeared || reduceMotion ? 1 : 0)
            .accessibilityHidden(true)

            VStack(spacing: 8) {
                Text("today.celebration.eyebrow")
                    .font(.headline)
                    .foregroundStyle(.fadioCoralText)
                Text(verbatim: unlock?.badge?.name ?? String(localized: "today.celebration.fallback"))
                    .font(.largeTitle.weight(.heavy))
                    .foregroundStyle(.fadioInk)
                    .multilineTextAlignment(.center)
                if let description = unlock?.badge?.description {
                    Text(verbatim: description)
                        .font(.body)
                        .foregroundStyle(.fadioInk2)
                        .multilineTextAlignment(.center)
                }
                if let xp = unlock?.xp, xp > 0 {
                    Text(verbatim: String(localized: "today.celebration.xp \(Format.whole(xp))"))
                        .font(.headline)
                        .foregroundStyle(.fadioSuccessText)
                }
            }
            .padding(.horizontal)
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)

            Spacer()

            VStack(spacing: 12) {
                Button {
                    router.dismissFullScreen()
                    router.present(.you(.badges))
                } label: {
                    Text("today.celebration.seeBadges")
                }
                .buttonStyle(.fadioSecondaryWide)
                Button {
                    router.dismissFullScreen()
                } label: {
                    Text("today.celebration.continue")
                }
                .buttonStyle(.fadioPrimary)
            }
            .padding(.horizontal)
            .padding(.bottom)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.fadioBackground.ignoresSafeArea())
        .sensoryFeedback(.success, trigger: appeared)
        .onAppear {
            if reduceMotion {
                appeared = true
            } else {
                withAnimation(.spring(response: 0.5, dampingFraction: 0.6)) { appeared = true }
            }
        }
    }
}
