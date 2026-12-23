import SwiftUI

/// Une pomme entière avec sa feuille : ce qu'on a mangé. SF Symbols n'a pas de pomme.
struct AppleShape: Shape {
    func path(in rect: CGRect) -> Path {
        let side = min(rect.width, rect.height)
        let origin = CGPoint(x: rect.midX - side / 2, y: rect.midY - side / 2)
        func point(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: origin.x + x * side, y: origin.y + y * side) }
        var path = Path()
        // Le fruit : un creux en haut, deux épaules rondes, un léger creux en bas.
        path.move(to: point(0.50, 0.34))
        path.addCurve(to: point(0.90, 0.54), control1: point(0.66, 0.22), control2: point(0.90, 0.28))
        path.addCurve(to: point(0.62, 0.97), control1: point(0.90, 0.78), control2: point(0.76, 0.99))
        path.addCurve(to: point(0.38, 0.97), control1: point(0.55, 0.96), control2: point(0.45, 0.96))
        path.addCurve(to: point(0.10, 0.54), control1: point(0.24, 0.99), control2: point(0.10, 0.78))
        path.addCurve(to: point(0.50, 0.34), control1: point(0.10, 0.28), control2: point(0.34, 0.22))
        path.closeSubpath()
        // La feuille.
        path.move(to: point(0.51, 0.25))
        path.addQuadCurve(to: point(0.74, 0.02), control: point(0.52, 0.04))
        path.addQuadCurve(to: point(0.51, 0.25), control: point(0.74, 0.24))
        path.closeSubpath()
        return path
    }
}

/// La pastille de `FadioIconBadge`, avec la pomme.
struct AppleIconBadge: View {
    var color: Color = .fadioViolet
    var size: CGFloat = 28

    var body: some View {
        AppleShape()
            .fill(color)
            .frame(width: size * 0.54, height: size * 0.54)
            .frame(width: size, height: size)
            .background(color.opacity(0.15), in: RoundedRectangle(cornerRadius: size * 0.32, style: .continuous))
            .accessibilityHidden(true)
    }
}
