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
                // Les badges sont ambrés (direction artistique) : le dégradé reste réservé aux héros.
                ZStack {
                    Circle()
                        .fill(Color.fadioAmber)
                        .frame(width: medalSize * 0.45, height: medalSize * 0.45)
                        .overlay(Circle().strokeBorder(Color.fadioSurface, lineWidth: 3))
                        .fadioShadow(1.6)
                    Image(systemName: unlock?.symbol ?? "rosette")
                        .font(.system(size: medalSize * 0.22, weight: .bold))
                        .foregroundStyle(Color.black.opacity(0.78))
                }
            }
            .scaleEffect(appeared || reduceMotion ? 1 : 0.6)
            .opacity(appeared || reduceMotion ? 1 : 0)
            .accessibilityHidden(true)

            VStack(spacing: 8) {
                Text("today.celebration.eyebrow")
                    .font(.headline)
                    .textCase(.uppercase)
                    .foregroundStyle(.fadioAmberText)
                Text(verbatim: unlock?.displayTitle ?? String(localized: "today.celebration.fallback"))
                    .font(.largeTitle.weight(.heavy))
                    .foregroundStyle(.fadioInk)
                    .multilineTextAlignment(.center)
                if let description = unlock?.displayDetail {
                    Text(verbatim: description)
                        .font(.body)
                        .foregroundStyle(.fadioInk2)
                        .multilineTextAlignment(.center)
                }
                if let xp = unlock?.xp, xp > 0 {
                    Text(verbatim: String(localized: "today.celebration.xp \(Format.whole(xp))"))
                        .font(.headline.monospacedDigit())
                        .foregroundStyle(.fadioAmberText)
                        .padding(.horizontal, FadioSpacing.s)
                        .padding(.vertical, FadioSpacing.xxs)
                        .background(Color.fadioAmber.opacity(0.16), in: Capsule())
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

// MARK: - Le nom et le visuel d'un déblocage (célébration, profil)

extension BadgeUnlock {
    var displayTitle: String {
        switch content {
        case .badge(let name): return name ?? String(localized: "today.celebration.fallback")
        case .levelUp(let level):
            return level.map { String(localized: "today.celebration.level \($0)") } ?? String(localized: "today.celebration.level.generic")
        case .objective(let title): return title ?? String(localized: "today.celebration.objective")
        }
    }

    var displayDetail: String? {
        switch content {
        case .badge: return badge?.description
        case .levelUp: return String(localized: "today.celebration.level.detail")
        case .objective(let title): return title == nil ? nil : String(localized: "today.celebration.objective")
        }
    }

    var symbol: String {
        switch content {
        case .badge: return "rosette"
        case .levelUp: return "star.fill"
        case .objective: return "target"
        }
    }
}
