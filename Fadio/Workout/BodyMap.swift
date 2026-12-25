import SwiftUI
import FadioFeatures

/// Le mannequin de FitTrack, de face et de dos : chaque muscle travaillé prend du violet, plus soutenu quand il a plus de séries.
struct BodyMapView: View {
    let shares: [MuscleShare]

    static let aspectRatio: CGFloat = 1445 / 1285

    private static let idle = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark ? UIColor(red: 0x55 / 255, green: 0x50 / 255, blue: 0x6B / 255, alpha: 1)
                                           : UIColor(red: 0xC3 / 255, green: 0xBE / 255, blue: 0xD6 / 255, alpha: 1)
    })

    var body: some View {
        let levels = Dictionary(shares.map { ($0.group, $0.intensity) }, uniquingKeysWith: max)
        Canvas { context, size in
            let scale = min(size.width / 1445, size.height / 1285)
            context.translateBy(x: (size.width - 1445 * scale) / 2, y: (size.height - 1285 * scale) / 2)
            context.scaleBy(x: scale, y: scale)
            context.translateBy(x: 0, y: -95)
            // Les muscles travaillés passent au-dessus, le plus sollicité en dernier.
            let parts = BodyMapShape.parts.map { ($0.path, $0.group.flatMap { levels[$0] } ?? 0) }.sorted { $0.1 < $1.1 }
            for (path, level) in parts {
                context.fill(path, with: .color(Self.idle.opacity(level > 0 ? 0.35 : 1)))
                if level > 0 { context.fill(path, with: .color(Color.fadioViolet.opacity(0.35 + 0.65 * level))) }
            }
        }
        .aspectRatio(Self.aspectRatio, contentMode: .fit)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("workout.muscles.title"))
        .accessibilityValue(Text(verbatim: shares.map { "\(WorkoutText.muscleGroup($0.group)), \(WorkoutText.halfSets($0.sets))" }.joined(separator: ". ")))
    }
}

/// Devant une séance passée : son mannequin, pour reconnaître « Jambes » et « Push » d'un coup d'œil. Une icône sinon (cardio, ou pas encore lu).
struct SessionBadge: View {
    let focus: SessionFocus?

    private static let width: CGFloat = 48
    private static let height: CGFloat = 42

    var body: some View {
        Group {
            if let muscles = focus?.muscles, !muscles.isEmpty {
                BodyMapView(shares: muscles)
            } else {
                FadioIconBadge(systemName: symbol, color: .fadioCoral, size: 40)
            }
        }
        .frame(width: Self.width, height: Self.height)
        .accessibilityHidden(true)
    }

    private var symbol: String {
        if focus?.isCardio == true { return "figure.run" }
        return "figure.strengthtraining.traditional"
    }
}

/// Les tracés, lus une seule fois.
private enum BodyMapShape {
    struct Part {
        let group: MuscleGroup?
        let path: Path
    }

    static let parts: [Part] = (BodyMapPaths.front + BodyMapPaths.back).map { part in
        var path = Path()
        for text in part.paths { append(text, to: &path) }
        return Part(group: groups[part.slug], path: path)
    }

    private static let groups: [String: MuscleGroup] = [
        "chest": .chest, "abs": .core, "obliques": .core, "biceps": .biceps, "triceps": .triceps, "deltoids": .shoulders,
        "forearm": .forearms, "trapezius": .back, "upper-back": .back, "lower-back": .back, "quadriceps": .quads,
        "hamstring": .hamstrings, "gluteal": .glutes, "calves": .calves, "adductors": .hips,
    ]

    /// Les tracés n'ont que quatre commandes, en coordonnées absolues : M, L, C, Z.
    private static func append(_ text: String, to path: inout Path) {
        let tokens = text.split(separator: " ")
        var index = 0
        func point() -> CGPoint {
            defer { index += 2 }
            guard index + 1 < tokens.count, let x = Double(tokens[index]), let y = Double(tokens[index + 1]) else { return .zero }
            return CGPoint(x: x, y: y)
        }
        while index < tokens.count {
            let command = tokens[index]
            index += 1
            switch command {
            case "M": path.move(to: point())
            case "L": path.addLine(to: point())
            case "C":
                let first = point(), second = point(), end = point()
                path.addCurve(to: end, control1: first, control2: second)
            default: path.closeSubpath()
            }
        }
    }
}

/// Les séries par muscle, du plus travaillé au moins travaillé.
struct MuscleRows: View {
    let shares: [MuscleShare]

    var body: some View {
        Grid(alignment: .leading, horizontalSpacing: FadioSpacing.s, verticalSpacing: FadioSpacing.xs) {
            ForEach(shares) { share in
                GridRow {
                    Text(verbatim: WorkoutText.muscleGroup(share.group))
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Color.fadioInk)
                    GeometryReader { geometry in
                        ZStack(alignment: .leading) {
                            Capsule().fill(Color.fadioTrack)
                            Capsule()
                                .fill(Color.fadioViolet)
                                .frame(width: geometry.size.width * max(0.06, share.intensity))
                        }
                    }
                    .frame(height: 8)
                    Text(verbatim: share.sets.formatted(.number.precision(.fractionLength(0...1))))
                        .font(.subheadline.weight(.heavy).monospacedDigit())
                        .foregroundStyle(Color.fadioInk)
                        .gridColumnAlignment(.trailing)
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(Text(verbatim: WorkoutText.muscleGroup(share.group)))
                .accessibilityValue(Text(verbatim: WorkoutText.halfSets(share.sets)))
            }
        }
    }
}

/// La carte « Muscles travaillés » du bilan et de l'historique.
struct MusclesCard: View {
    let shares: [MuscleShare]

    var body: some View {
        FadioCard {
            Text("workout.muscles.title")
                .font(.headline.weight(.heavy))
                .accessibilityAddTraits(.isHeader)
            BodyMapView(shares: shares)
                .frame(maxHeight: 230)
                .frame(maxWidth: .infinity)
            MuscleRows(shares: shares)
        }
    }
}

/// Le grand mannequin, ouvert depuis l'en-tête de la séance.
struct MusclesSheet: View {
    let shares: [MuscleShare]
    let completedSets: Int

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: FadioSpacing.m) {
                    Text("workout.muscles.sets \(completedSets)")
                        .font(.subheadline)
                        .foregroundStyle(Color.fadioInk2)
                    BodyMapView(shares: shares)
                        .frame(maxHeight: 250)
                        .frame(maxWidth: .infinity)
                    if shares.isEmpty {
                        Text("workout.muscles.empty")
                            .font(.subheadline)
                            .foregroundStyle(Color.fadioInk2)
                            .frame(maxWidth: .infinity)
                            .multilineTextAlignment(.center)
                    } else {
                        MuscleRows(shares: shares)
                        Text("workout.muscles.half")
                            .font(.footnote)
                            .foregroundStyle(Color.fadioInk2)
                    }
                }
                .padding(.horizontal, FadioSpacing.l)
                .padding(.bottom, FadioSpacing.xl)
            }
            .background(Color.fadioSurface)
            .navigationTitle("workout.muscles.title")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("workout.close") { dismiss() } }
            }
        }
        .presentationDetents([.medium, .large])
    }
}
