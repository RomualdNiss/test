import SwiftUI
import UIKit

/// Retours haptiques communs : un geste = un retour, jamais deux à la suite.
@MainActor
enum Haptics {
    /// Un ajout rapide (eau, aliment, série).
    static func tap() {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
    }

    /// Un objectif atteint, un record, une séance terminée.
    static func success() {
        UINotificationFeedbackGenerator().notificationOccurred(.success)
    }

    /// Un réglage qui change de cran (sélecteur, pas de 10 g).
    static func selection() {
        UISelectionFeedbackGenerator().selectionChanged()
    }

    static func warning() {
        UINotificationFeedbackGenerator().notificationOccurred(.warning)
    }
}

/// Squelette de chargement : la forme du contenu, qui pulse doucement (immobile si « Réduire les animations »).
struct FadioSkeleton: ViewModifier {
    var active: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var dimmed = false

    @ViewBuilder
    func body(content: Content) -> some View {
        if active {
            content
                .redacted(reason: .placeholder)
                .opacity(dimmed ? 0.5 : 1)
                .allowsHitTesting(false)
                .onAppear {
                    guard !reduceMotion else { return }
                    withAnimation(.easeInOut(duration: 0.9).repeatForever(autoreverses: true)) { dimmed = true }
                }
        } else {
            content
        }
    }
}

extension View {
    func fadioSkeleton(_ active: Bool) -> some View {
        modifier(FadioSkeleton(active: active))
    }
}
