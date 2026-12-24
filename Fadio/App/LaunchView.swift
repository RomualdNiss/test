import SwiftUI

/// L'ouverture de l'app : le logo arrive en rebondissant, « FADIO » s'écrit lettre par lettre, puis le logo
/// sautille tant que la session se charge. Avec « Réduire les animations », tout est posé, sans mouvement.
struct LaunchView: View {
    /// Le temps d'un saut complet : même si tout est prêt avant, l'animation n'est pas coupée en plein vol.
    static let minimumDuration = 1.3

    /// Faux : l'image posée, sans mouvement (captures des tests).
    var isAnimated = true

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var hasArrived = false

    private var moves: Bool { isAnimated && !reduceMotion }
    private var isSettled: Bool { hasArrived || !moves }

    var body: some View {
        VStack(spacing: 18) {
            Group {
                if moves {
                    KeyframeAnimator(initialValue: LaunchHop(), repeating: true) { hop in
                        logo(hop)
                    } keyframes: { _ in
                        KeyframeTrack(\.lift) {
                            LinearKeyframe(0, duration: 0.6)
                            CubicKeyframe(36, duration: 0.22)
                            CubicKeyframe(0, duration: 0.2)
                            LinearKeyframe(0, duration: 0.28)
                        }
                        KeyframeTrack(\.squash) {
                            LinearKeyframe(0, duration: 0.45)
                            CubicKeyframe(0.1, duration: 0.15)
                            CubicKeyframe(-0.06, duration: 0.22)
                            CubicKeyframe(0, duration: 0.2)
                            CubicKeyframe(0.12, duration: 0.1)
                            CubicKeyframe(0, duration: 0.18)
                        }
                    }
                } else {
                    logo(LaunchHop())
                }
            }
            .scaleEffect(isSettled ? 1 : 0.3)
            .opacity(isSettled ? 1 : 0)
            .animation(.spring(response: 0.42, dampingFraction: 0.58), value: hasArrived)
            name
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.fadioBackground.ignoresSafeArea())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("state.loading"))
        .onAppear { hasArrived = true }
    }

    private func logo(_ hop: LaunchHop) -> some View {
        VStack(spacing: 10) {
            MascotView(pose: .icon, size: 132)
                .scaleEffect(x: 1 + hop.squash, y: 1 - hop.squash, anchor: .bottom)
                .offset(y: -hop.lift)
            // L'ombre au sol rétrécit quand le logo décolle.
            Ellipse()
                .fill(Color.fadioInk.opacity(0.1))
                .frame(width: 84, height: 9)
                .scaleEffect(1 - hop.lift / 90)
        }
    }

    private var name: some View {
        HStack(spacing: 5) {
            ForEach(Array("FADIO".enumerated()), id: \.offset) { index, letter in
                Text(verbatim: String(letter))
                    .font(.system(size: 30, weight: .black, design: .rounded))
                    .foregroundStyle(Color.fadioInk)
                    .offset(y: isSettled ? 0 : 14)
                    .opacity(isSettled ? 1 : 0)
                    .animation(.spring(response: 0.36, dampingFraction: 0.6).delay(0.25 + Double(index) * 0.06), value: hasArrived)
            }
        }
    }
}

/// Un instant du saut : la hauteur, et l'écrasement (négatif : étiré).
private struct LaunchHop {
    var lift: CGFloat = 0
    var squash: CGFloat = 0
}
