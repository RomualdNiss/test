import SwiftUI

/// Anneau de progression (objectifs du jour, macros, forme). Décoratif : la carte porte le libellé VoiceOver.
struct FadioRing: View {
    var progress: Double
    var color: Color
    var lineWidth: CGFloat = 10
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var shown: Double = 0

    var body: some View {
        ZStack {
            Circle()
                .stroke(Color("Track"), lineWidth: lineWidth)
            Circle()
                .trim(from: 0, to: clamped(shown))
                .stroke(color, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
        }
        .padding(lineWidth / 2)
        .onAppear { update() }
        .onChange(of: progress) { update() }
        .accessibilityHidden(true)
    }

    private func update() {
        if reduceMotion {
            shown = progress
        } else {
            withAnimation(FadioMotion.fill) { shown = progress }
        }
    }
}

/// Jauge en demi-cercle (forme du jour, balance calorique).
struct FadioSemiGauge: View {
    var progress: Double
    var color: Color
    var lineWidth: CGFloat = 12
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var shown: Double = 0

    var body: some View {
        ZStack {
            HalfArc(inset: lineWidth / 2)
                .stroke(Color("Track"), style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
            HalfArc(inset: lineWidth / 2)
                .trim(from: 0, to: clamped(shown))
                .stroke(color, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
        }
        .aspectRatio(2, contentMode: .fit)
        .onAppear { update() }
        .onChange(of: progress) { update() }
        .accessibilityHidden(true)
    }

    private func update() {
        if reduceMotion {
            shown = progress
        } else {
            withAnimation(FadioMotion.fill) { shown = progress }
        }
    }
}

/// Barre de progression horizontale (macros, objectifs du mois).
struct FadioProgressBar: View {
    var progress: Double
    var color: Color
    var height: CGFloat = 8

    var body: some View {
        GeometryReader { geometry in
            ZStack(alignment: .leading) {
                Capsule().fill(Color("Track"))
                Capsule()
                    .fill(color)
                    .frame(width: max(height, geometry.size.width * clamped(progress)))
                    .opacity(progress > 0 ? 1 : 0)
            }
        }
        .frame(height: height)
        .accessibilityHidden(true)
    }
}

/// Barre centrée sur zéro (balance) : le déficit part vers la gauche, le surplus vers la droite, un trait marque
/// la cible. Positions de −1 à 1. Décoratif : la valeur est toujours écrite à côté.
struct FadioCenteredBar: View {
    var value: Double?
    var goal: Double?
    var color: Color
    var height: CGFloat = 4

    var body: some View {
        GeometryReader { geometry in
            let half = geometry.size.width / 2
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(Color("Track"))
                    .frame(height: height)
                if let value {
                    let length = min(max(abs(value), 0), 1) * half
                    Capsule()
                        .fill(color)
                        .frame(width: length, height: height)
                        .offset(x: value < 0 ? half - length : half)
                }
                // Le zéro, au milieu.
                RoundedRectangle(cornerRadius: 1)
                    .fill(Color("Ink3"))
                    .frame(width: 2, height: height + 4)
                    .offset(x: half - 1)
                if let goal {
                    RoundedRectangle(cornerRadius: 1.5)
                        .fill(Color("Ink"))
                        .frame(width: 3, height: height + 8)
                        .offset(x: min(max(half + min(max(goal, -1), 1) * half - 1.5, 0), geometry.size.width - 3))
                }
            }
            .frame(height: geometry.size.height)
        }
        .frame(height: height + 8)
        // Le déficit reste à gauche, même dans une langue qui s'écrit de droite à gauche.
        .environment(\.layoutDirection, .leftToRight)
        .accessibilityHidden(true)
    }
}

/// Barre empilée des trois macros, proportionnelle aux calories (protéines et glucides × 4, lipides × 9).
struct FadioMacroStack: View {
    var protein: Double
    var carbs: Double
    var fat: Double
    var height: CGFloat = 6

    var body: some View {
        let parts: [(MacroKind, Double)] = [(.protein, protein * 4), (.carbs, carbs * 4), (.fat, fat * 9)]
        let total = max(parts.reduce(0) { $0 + $1.1 }, 0.0001)
        GeometryReader { geometry in
            HStack(spacing: 2) {
                ForEach(parts, id: \.0) { part in
                    RoundedRectangle(cornerRadius: 2, style: .continuous)
                        .fill(part.0.fill)
                        .frame(width: max(0, (geometry.size.width - 4) * part.1 / total))
                }
            }
        }
        .frame(height: height)
        .clipShape(Capsule())
        .accessibilityHidden(true)
    }
}

/// Arc de 180° posé sur le bas du cadre.
struct HalfArc: Shape {
    var inset: CGFloat = 0

    func path(in rect: CGRect) -> Path {
        let radius = max(0, min(rect.width / 2, rect.height) - inset)
        var path = Path()
        path.addArc(
            center: CGPoint(x: rect.midX, y: rect.maxY - inset),
            radius: radius,
            startAngle: .degrees(180),
            endAngle: .degrees(0),
            clockwise: false
        )
        return path
    }
}

private func clamped(_ value: Double) -> Double {
    min(max(value, 0), 1)
}
