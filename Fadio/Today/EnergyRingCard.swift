import SwiftUI
import FadioFeatures

/// L'anneau d'énergie et les macros du jour, tels que l'API les calcule.
struct EnergyRingCard: View {
    let ring: DayEnergy
    @ScaledMetric(relativeTo: .largeTitle) private var ringSize = 132
    @ScaledMetric(relativeTo: .largeTitle) private var lineWidth = 14
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        TodayCard {
            let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 16)) : AnyLayout(HStackLayout(spacing: 20))
            layout {
                ZStack {
                    Circle()
                        .stroke(Color.accentColor.opacity(0.15), lineWidth: lineWidth)
                    Circle()
                        .trim(from: 0, to: ring.fraction)
                        .stroke(Color.accentColor, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                    VStack(spacing: 2) {
                        if let remaining = ring.remaining {
                            Text(verbatim: Format.whole(abs(remaining)))
                                .font(.title.weight(.bold).monospacedDigit())
                                .minimumScaleFactor(0.6)
                            Text(remaining >= 0 ? LocalizedStringKey("today.ring.remaining") : LocalizedStringKey("today.ring.over"))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        } else if let eaten = ring.eaten {
                            Text(verbatim: Format.whole(eaten))
                                .font(.title.weight(.bold).monospacedDigit())
                                .minimumScaleFactor(0.6)
                            Text("today.ring.eaten")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        } else {
                            Text("today.ring.empty")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .multilineTextAlignment(.center)
                        }
                    }
                    .padding(lineWidth * 1.5)
                }
                .frame(width: ringSize, height: ringSize)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(Text("today.ring.a11y.label"))
                .accessibilityValue(Text(verbatim: ringValue))

                VStack(alignment: .leading, spacing: 10) {
                    if let goal = ring.goal {
                        Text(verbatim: String(localized: "today.ring.goal \(Format.whole(goal))"))
                            .font(.subheadline.weight(.semibold))
                    }
                    if let bonus = ring.adaptiveBonus, bonus > 0 {
                        Label {
                            Text(verbatim: String(localized: "home.kcal.bonus \(Format.whole(bonus))"))
                        } icon: {
                            Image(systemName: "bolt.fill")
                        }
                        .font(.footnote)
                        .foregroundStyle(Color("Success"))
                    }
                    MacroBar(name: "macro.protein", value: ring.proteinValue, goal: ring.proteinGoal, color: Color("Coral"))
                    MacroBar(name: "macro.carbs", value: ring.carbsValue, goal: ring.carbsGoal, color: Color("Sky"))
                    MacroBar(name: "macro.fat", value: ring.fatValue, goal: ring.fatGoal, color: Color.accentColor)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    private var ringValue: String {
        var parts: [String] = []
        if let eaten = ring.eaten { parts.append(String(localized: "today.ring.a11y.eaten \(Format.whole(eaten))")) }
        if let goal = ring.goal { parts.append(String(localized: "today.ring.goal \(Format.whole(goal))")) }
        if let remaining = ring.remaining {
            parts.append(remaining >= 0
                         ? String(localized: "today.ring.a11y.remaining \(Format.whole(remaining))")
                         : String(localized: "today.ring.a11y.over \(Format.whole(-remaining))"))
        }
        return parts.joined(separator: ", ")
    }
}

private struct MacroBar: View {
    let name: LocalizedStringKey
    let value: Double?
    let goal: Double?
    let color: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(name)
                Spacer()
                Text(verbatim: amount)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
            .font(.footnote)
            ProgressView(value: fraction)
                .tint(color)
                .accessibilityHidden(true)
        }
        .accessibilityElement(children: .combine)
    }

    private var fraction: Double {
        guard let value, let goal, goal > 0 else { return 0 }
        return min(max(value / goal, 0), 1)
    }

    private var amount: String {
        switch (value, goal) {
        case let (v?, g?): return "\(Format.grams(v)) / \(Format.grams(g))"
        case let (v?, nil): return Format.grams(v)
        case let (nil, g?): return "— / \(Format.grams(g))"
        default: return "—"
        }
    }
}
