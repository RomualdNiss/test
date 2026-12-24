import SwiftUI
import UIKit

/// Glisser une ligne vers la gauche pour la supprimer, hors d'une `List` : un petit glissé montre la corbeille,
/// un grand supprime d'un coup. Pour VoiceOver, la même action reste dans le menu de la ligne.
struct SwipeToDelete<Content: View>: View {
    let delete: () -> Void
    @ViewBuilder let content: Content

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var offset: CGFloat = 0
    @State private var isOpen = false
    @State private var width: CGFloat = 0

    private let buttonWidth: CGFloat = 72

    var body: some View {
        content
            .offset(x: offset)
            .frame(maxWidth: .infinity)
            .background(alignment: .trailing) {
                if offset < 0 { trash }
            }
            .clipped()
            .contentShape(Rectangle())
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
            .gesture(HorizontalPan(isOpen: isOpen, onChange: { drag($0) }, onEnd: { release($0, $1) }))
    }

    private var trash: some View {
        Button(action: remove) {
            Image(systemName: "trash")
                .font(.subheadline.weight(.heavy))
                .foregroundStyle(Color.white)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color.red, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
        .buttonStyle(.plain)
        .frame(width: max(0, -offset - 6))
        .accessibilityLabel(Text("workout.set.delete"))
    }

    private func drag(_ translation: CGFloat) {
        offset = min(0, (isOpen ? -buttonWidth : 0) + translation)
    }

    private func release(_ translation: CGFloat, _ velocity: CGFloat) {
        drag(translation)
        if width > 0, -offset > width * 0.55 { return remove() }
        settle(open: velocity < -400 || (velocity < 400 && -offset > buttonWidth / 2))
    }

    private func settle(open: Bool) {
        isOpen = open
        withAnimation(reduceMotion ? nil : .snappy(duration: 0.25)) { offset = open ? -buttonWidth : 0 }
    }

    private func remove() {
        Haptics.tap()
        withAnimation(reduceMotion ? nil : .snappy(duration: 0.2)) { offset = -width }
        delete()
    }
}

/// Un glissé horizontal qui laisse le défilement vertical tranquille.
private struct HorizontalPan: UIGestureRecognizerRepresentable {
    let isOpen: Bool
    let onChange: (CGFloat) -> Void
    let onEnd: (CGFloat, CGFloat) -> Void

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var isOpen = false

        func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
            guard let pan = gestureRecognizer as? UIPanGestureRecognizer else { return false }
            let velocity = pan.velocity(in: pan.view)
            // Vers la droite seulement pour refermer.
            return abs(velocity.x) > abs(velocity.y) * 1.5 && (velocity.x < 0 || isOpen)
        }
    }

    func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator { Coordinator() }

    func makeUIGestureRecognizer(context: Context) -> UIPanGestureRecognizer {
        let pan = UIPanGestureRecognizer()
        pan.delegate = context.coordinator
        return pan
    }

    func updateUIGestureRecognizer(_ recognizer: UIPanGestureRecognizer, context: Context) {
        context.coordinator.isOpen = isOpen
    }

    func handleUIGestureRecognizerAction(_ recognizer: UIPanGestureRecognizer, context: Context) {
        let translation = recognizer.translation(in: recognizer.view).x
        switch recognizer.state {
        case .changed: onChange(translation)
        case .ended: onEnd(translation, recognizer.velocity(in: recognizer.view).x)
        case .cancelled, .failed: onEnd(0, 0)
        default: break
        }
    }
}
