import SwiftUI

// Petits graphiques du lot Aujourd'hui, génériques (courbe, verre d'eau, barre empilée).
// Toujours décoratifs : la carte qui les porte écrit la valeur et donne le libellé VoiceOver.

/// Une petite courbe (poids sur 7 jours, pas…). Les valeurs sont normalisées entre leur min et leur max.
struct TodaySparkline: View {
    var values: [Double]
    var color: Color = .fadioViolet
    var lineWidth: CGFloat = 2.5

    var body: some View {
        GeometryReader { geometry in
            let points = Self.points(values, in: geometry.size, inset: lineWidth)
            ZStack {
                Path { path in
                    guard let first = points.first else { return }
                    path.move(to: first)
                    for point in points.dropFirst() { path.addLine(to: point) }
                }
                .stroke(color, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round, lineJoin: .round))
                if let last = points.last {
                    Circle()
                        .fill(color)
                        .frame(width: lineWidth * 2.6, height: lineWidth * 2.6)
                        .position(last)
                }
            }
        }
        .accessibilityHidden(true)
    }

    static func points(_ values: [Double], in size: CGSize, inset: CGFloat) -> [CGPoint] {
        guard values.count > 1, let low = values.min(), let high = values.max() else {
            if values.count == 1 { return [CGPoint(x: size.width / 2, y: size.height / 2)] }
            return []
        }
        let span = max(high - low, 0.0001)
        let width = max(size.width - inset * 2, 1)
        let height = max(size.height - inset * 2, 1)
        var points: [CGPoint] = []
        for index in values.indices {
            let x = inset + width * CGFloat(index) / CGFloat(values.count - 1)
            let y = inset + height * (1 - CGFloat((values[index] - low) / span))
            points.append(CGPoint(x: x, y: y))
        }
        return points
    }
}

/// Un verre qui se remplit (hydratation). L'eau monte doucement, sauf avec « Réduire les animations ».
struct TodayWaterGlass: View {
    var progress: Double
    var color: Color = .fadioSky
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var shown: Double = 0

    var body: some View {
        ZStack(alignment: .bottom) {
            GlassShape()
                .fill(color.opacity(0.12))
            Rectangle()
                .fill(color)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .scaleEffect(x: 1, y: CGFloat(min(max(shown, 0), 1)), anchor: .bottom)
                .clipShape(GlassShape())
            GlassShape()
                .stroke(color.opacity(0.55), lineWidth: 2)
        }
        .aspectRatio(0.7, contentMode: .fit)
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

/// La silhouette d'un verre, plus large en haut.
struct GlassShape: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        let inset = rect.width * 0.1
        let corner = rect.width * 0.12
        path.move(to: CGPoint(x: rect.minX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX - inset, y: rect.maxY - corner))
        path.addQuadCurve(to: CGPoint(x: rect.maxX - inset - corner, y: rect.maxY),
                          control: CGPoint(x: rect.maxX - inset, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.minX + inset + corner, y: rect.maxY))
        path.addQuadCurve(to: CGPoint(x: rect.minX + inset, y: rect.maxY - corner),
                          control: CGPoint(x: rect.minX + inset, y: rect.maxY))
        path.closeSubpath()
        return path
    }
}

/// Un segment de barre empilée.
struct TodayBarSegment: Identifiable {
    let id: Int
    let fraction: Double
    let color: Color
}

/// Une barre empilée horizontale (parts d'un total).
struct TodayStackedBar: View {
    var segments: [TodayBarSegment]
    var height: CGFloat = 10

    var body: some View {
        GeometryReader { geometry in
            HStack(spacing: 2) {
                ForEach(segments) { segment in
                    Capsule()
                        .fill(segment.color)
                        .frame(width: max(0, (geometry.size.width - CGFloat(max(segments.count - 1, 0)) * 2) * CGFloat(min(max(segment.fraction, 0), 1))))
                }
            }
        }
        .frame(height: height)
        .accessibilityHidden(true)
    }
}
