import SwiftUI
import WidgetKit
import AppIntents
import FadioFeatures

/// Widget Aujourd'hui (petit, moyen, grand) : énergie restante selon l'API, eau avec bouton +250 ml,
/// pas et protéines, prochaine action. Restylé selon la DA (docs/redesign/03-direction-artistique.md).
struct TodayWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: FadioShared.WidgetKind.today, provider: SnapshotProvider()) { entry in
            TodayWidgetView(entry: entry)
                .containerBackground(WidgetPalette.surface, for: .widget)
        }
        .configurationDisplayName("surfaces.widget.today.name")
        .description("surfaces.widget.today.description")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
    }
}

struct TodayWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: SnapshotEntry

    var body: some View {
        if let snapshot = entry.snapshot, entry.isCurrent {
            switch family {
            case .systemLarge:
                LargeToday(snapshot: snapshot)
            case .systemMedium:
                MediumToday(snapshot: snapshot)
            default:
                SmallToday(snapshot: snapshot)
                    .widgetURL(snapshot.nextAction.link.url)
            }
        } else {
            WidgetEmptyState(entry: entry)
                .widgetURL(DeepLink.today.url)
        }
    }
}

/// L'énergie : reste (ou dépassement) donné par l'API, sinon l'apport du jour.
struct EnergySummary: View {
    let snapshot: WidgetSnapshot
    var large = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let remaining = snapshot.kcalRemaining {
                number(WidgetFormat.whole(abs(remaining)))
                Text(remaining >= 0 ? LocalizedStringKey("surfaces.widget.kcalLeft") : LocalizedStringKey("surfaces.widget.kcalOver"))
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(remaining >= 0 ? WidgetPalette.ink2 : WidgetPalette.coral)
            } else if let kcalIn = snapshot.kcalIn {
                number(WidgetFormat.whole(kcalIn))
                Text("surfaces.widget.kcalEaten")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(WidgetPalette.ink2)
            } else {
                Text("surfaces.widget.noEnergy")
                    .font(.caption)
                    .foregroundStyle(WidgetPalette.ink2)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private func number(_ value: Int) -> some View {
        Text(value, format: .number)
            .font(.system(large ? .largeTitle : .title, design: .rounded).weight(.black))
            .monospacedDigit()
            .foregroundStyle(WidgetPalette.ink)
            .minimumScaleFactor(0.6)
            .lineLimit(1)
            .widgetAccentable()
            .rollingNumber(Double(value))
    }
}

/// La jauge d'énergie (part de l'objectif du jour atteinte), avec sa flamme.
struct EnergyRing: View {
    let snapshot: WidgetSnapshot
    var lineWidth: CGFloat = 6

    var body: some View {
        ZStack {
            WidgetRing(fraction: snapshot.kcalFraction ?? 0,
                       color: snapshot.isOverKcal ? WidgetPalette.coralFill : WidgetPalette.violet,
                       lineWidth: lineWidth)
            Image(systemName: "flame.fill")
                .font(.caption.weight(.bold))
                .foregroundStyle(WidgetPalette.violet)
                .widgetAccentable()
        }
        .accessibilityHidden(true)
    }
}

/// L'eau du jour et le bouton +250 ml.
struct WaterRow: View {
    let snapshot: WidgetSnapshot

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 6) {
                waterText
                Spacer(minLength: 0)
                AddWaterButton()
            }
            VStack(alignment: .leading, spacing: 4) {
                waterText
                AddWaterButton(expands: true)
            }
        }
    }

    private var waterText: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 3) {
                Image(systemName: "drop.fill")
                    .foregroundStyle(WidgetPalette.skyFill)
                    .widgetAccentable()
                Text(verbatim: WidgetFormat.liters(snapshot.waterLiters ?? 0))
                    .font(.subheadline.weight(.bold))
                    .monospacedDigit()
                    .foregroundStyle(WidgetPalette.ink)
                    .rollingNumber(snapshot.waterLiters ?? 0)
            }
            if let goal = snapshot.waterGoalLiters {
                Text("surfaces.widget.waterGoal \(WidgetFormat.liters(goal))")
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(WidgetPalette.ink2)
            }
        }
        .lineLimit(1)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(Text("surfaces.widget.water.a11y \(WidgetFormat.liters(snapshot.waterLiters ?? 0))"))
    }
}

/// Une ligne « métrique » : icône, libellé, valeur, barre (pas, protéines, eau).
/// `value` nil : rien de mesuré, la ligne montre « — » (jamais un zéro) et VoiceOver dit « pas encore noté ».
struct MetricLine: View {
    let titleKey: LocalizedStringKey
    let systemImage: String
    let value: String?
    let fraction: Double?
    let fill: Color
    let tint: Color

    var body: some View {
        if value == nil {
            line.accessibilityValue(Text("surfaces.widget.value.missing"))
        } else {
            line
        }
    }

    private var line: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 4) {
                Image(systemName: systemImage)
                    .foregroundStyle(fill)
                    .widgetAccentable()
                    .accessibilityHidden(true)
                Text(titleKey)
                    .foregroundStyle(WidgetPalette.ink2)
                Spacer(minLength: 4)
                Text(verbatim: value ?? "—")
                    .monospacedDigit()
                    .foregroundStyle(value == nil ? WidgetPalette.ink2 : WidgetPalette.ink)
                    .accessibilityHidden(value == nil)
                    .contentTransition(.numericText())
            }
            .font(.caption.weight(.bold))
            .lineLimit(1)
            if let fraction {
                WidgetBar(fraction: fraction, color: fill, height: 5)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

/// Les pas du jour : « — » tant qu'aucun pas n'est arrivé (la base garde 0), seulement s'il y a un objectif à suivre.
struct StepsLine: View {
    let snapshot: WidgetSnapshot

    var body: some View {
        if let steps = snapshot.measuredSteps {
            MetricLine(titleKey: "surfaces.widget.steps.title", systemImage: "figure.walk",
                       value: WidgetFormat.whole(steps).formatted(), fraction: snapshot.stepsFraction,
                       fill: WidgetPalette.skyFill, tint: WidgetPalette.sky)
        } else if snapshot.stepsGoal != nil {
            MetricLine(titleKey: "surfaces.widget.steps.title", systemImage: "figure.walk",
                       value: nil, fraction: 0, fill: WidgetPalette.skyFill, tint: WidgetPalette.sky)
        }
    }
}

/// Le poids du jour ; sans pesée, « — » et un lien vers la pesée (jamais « 0 kg »).
struct WeightLine: View {
    let snapshot: WidgetSnapshot

    var body: some View {
        if let weight = snapshot.measuredWeightKg {
            MetricLine(titleKey: "surfaces.widget.weight.title", systemImage: "scalemass.fill",
                       value: WidgetFormat.kilograms(weight), fraction: nil,
                       fill: WidgetPalette.violet, tint: WidgetPalette.violetText)
        } else {
            Link(destination: DeepLink.weight.url) {
                MetricLine(titleKey: "surfaces.widget.weight.title", systemImage: "scalemass.fill",
                           value: nil, fraction: nil, fill: WidgetPalette.violet, tint: WidgetPalette.violetText)
            }
            .accessibilityHint(Text("surfaces.widget.weight.add.hint"))
        }
    }
}

/// La prochaine action (lien) et la mascotte du moment.
struct NextActionRow: View {
    let snapshot: WidgetSnapshot
    var mascotSize: CGFloat = 34

    var body: some View {
        Link(destination: snapshot.nextAction.link.url) {
            HStack(spacing: 6) {
                if let mascot = snapshot.mascot {
                    WidgetMascotImage(mascot: mascot, size: mascotSize)
                }
                Label(snapshot.nextAction.titleKey, systemImage: snapshot.nextAction.symbolName)
                    .font(.caption.weight(.heavy))
                    .foregroundStyle(WidgetPalette.violetText)
                    .lineLimit(2)
                    .widgetAccentable()
                Spacer(minLength: 0)
            }
            .frame(minHeight: 32)
        }
    }
}

struct SmallToday: View {
    let snapshot: WidgetSnapshot

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            WidgetHeader(titleKey: "surfaces.widget.energy.title", systemImage: "flame.fill", color: WidgetPalette.violetText)
            HStack(alignment: .top) {
                EnergySummary(snapshot: snapshot)
                Spacer(minLength: 4)
                EnergyRing(snapshot: snapshot, lineWidth: 5)
                    .frame(width: 36, height: 36)
            }
            Spacer(minLength: 0)
            WaterRow(snapshot: snapshot)
        }
    }
}

struct MediumToday: View {
    let snapshot: WidgetSnapshot

    var body: some View {
        HStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 6) {
                WidgetHeader(titleKey: "surfaces.widget.energy.title", systemImage: "flame.fill", color: WidgetPalette.violetText)
                HStack(alignment: .top) {
                    EnergySummary(snapshot: snapshot)
                    Spacer(minLength: 4)
                    EnergyRing(snapshot: snapshot, lineWidth: 5)
                        .frame(width: 40, height: 40)
                }
                Spacer(minLength: 0)
                WaterRow(snapshot: snapshot)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            VStack(alignment: .leading, spacing: 8) {
                StepsLine(snapshot: snapshot)
                if let protein = snapshot.proteinGrams {
                    MetricLine(titleKey: "surfaces.widget.protein.title", systemImage: "bolt.fill",
                               value: WidgetFormat.grams(protein), fraction: snapshot.proteinFraction,
                               fill: WidgetPalette.coralFill, tint: WidgetPalette.coral)
                }
                Spacer(minLength: 0)
                NextActionRow(snapshot: snapshot, mascotSize: 30)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

/// Grand : « Ma journée », l'énergie en vedette, l'eau, les pas, les protéines, le poids, puis l'action.
struct LargeToday: View {
    let snapshot: WidgetSnapshot

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            WidgetHeader(titleKey: "surfaces.widget.day.title", systemImage: "sparkles", color: WidgetPalette.violetText)
            HStack(spacing: 14) {
                ZStack {
                    WidgetRing(fraction: snapshot.kcalFraction ?? 0,
                               color: snapshot.isOverKcal ? WidgetPalette.coralFill : WidgetPalette.violet,
                               lineWidth: 10)
                    EnergySummary(snapshot: snapshot)
                        .multilineTextAlignment(.center)
                        .padding(14)
                }
                .frame(width: 112, height: 112)
                VStack(alignment: .leading, spacing: 8) {
                    if let kcalIn = snapshot.kcalIn {
                        MetricLine(titleKey: "surfaces.widget.eaten.title", systemImage: "fork.knife",
                                   value: WidgetFormat.whole(kcalIn).formatted(), fraction: nil,
                                   fill: WidgetPalette.violet, tint: WidgetPalette.violetText)
                    }
                    if let goal = snapshot.kcalGoal {
                        MetricLine(titleKey: "surfaces.widget.goal.title", systemImage: "target",
                                   value: WidgetFormat.whole(goal).formatted(), fraction: nil,
                                   fill: WidgetPalette.violet, tint: WidgetPalette.violetText)
                    }
                    WeightLine(snapshot: snapshot)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            VStack(alignment: .leading, spacing: 8) {
                MetricLine(titleKey: "surfaces.widget.water.title", systemImage: "drop.fill",
                           value: WidgetFormat.liters(snapshot.waterLiters ?? 0), fraction: snapshot.waterFraction ?? 0,
                           fill: WidgetPalette.skyFill, tint: WidgetPalette.sky)
                StepsLine(snapshot: snapshot)
                if let protein = snapshot.proteinGrams {
                    MetricLine(titleKey: "surfaces.widget.protein.title", systemImage: "bolt.fill",
                               value: WidgetFormat.grams(protein), fraction: snapshot.proteinFraction,
                               fill: WidgetPalette.coralFill, tint: WidgetPalette.coral)
                }
            }
            Spacer(minLength: 0)
            HStack(spacing: 8) {
                NextActionRow(snapshot: snapshot, mascotSize: 40)
                AddWaterButton()
            }
        }
    }
}
