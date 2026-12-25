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
                .themedWidget()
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
        if let snapshot = entry.snapshot {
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
            WidgetEmptyState()
                .widgetURL(DeepLink.today.url)
        }
    }
}

/// Les calories du jour en un nombre et sa légende : ce qui reste (ou dépasse) selon l'API, sinon ce qui est mangé.
struct EnergyReading {
    let value: Double
    let caption: LocalizedStringKey
    let isOver: Bool

    init(_ snapshot: WidgetSnapshot) {
        if let remaining = snapshot.kcalRemaining {
            value = abs(remaining)
            isOver = remaining < 0
            caption = remaining < 0 ? "surfaces.widget.kcalOver" : "surfaces.widget.kcalLeft"
        } else {
            value = snapshot.kcalIn ?? 0
            isOver = false
            caption = "surfaces.widget.kcalEaten"
        }
    }
}

/// L'anneau d'énergie avec son nombre au centre. Nouvelle journée : la mascotte dit bonjour à la place du nombre,
/// tant que le serveur n'a pas donné l'objectif du jour.
struct EnergyDial: View {
    let snapshot: WidgetSnapshot
    let size: CGFloat
    var lineWidth: CGFloat = 8

    var body: some View {
        let reading = EnergyReading(snapshot)
        ZStack {
            WidgetRing(fraction: snapshot.kcalFraction ?? 0,
                       color: snapshot.isOverKcal ? WidgetPalette.coralFill : WidgetPalette.violet, lineWidth: lineWidth)
            if snapshot.isNewDay {
                WidgetMascotImage(mascot: .hello, size: size * 0.62, symbol: "sun.max.fill")
            } else {
                VStack(spacing: 0) {
                    Text(WidgetFormat.whole(reading.value), format: .number)
                        .font(.system(size: size * 0.24, weight: .black, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(WidgetPalette.ink)
                        .lineLimit(1)
                        .widgetAccentable()
                        .rollingNumber(reading.value)
                    Text(reading.caption)
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(reading.isOver ? WidgetPalette.coral : WidgetPalette.ink2)
                        .multilineTextAlignment(.center)
                        .lineLimit(2)
                }
                .minimumScaleFactor(0.6)
                .padding(.horizontal, lineWidth + 4)
            }
        }
        .frame(width: size, height: size)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(snapshot.isNewDay ? Text("surfaces.widget.stale.title") : Text(verbatim: spoken(reading)))
    }

    private func spoken(_ reading: EnergyReading) -> String {
        let value = WidgetFormat.whole(reading.value)
        if snapshot.kcalRemaining == nil { return String(localized: "surfaces.widget.kcalEaten.full \(value)") }
        return reading.isOver ? String(localized: "surfaces.widget.kcalOver.full \(value)")
                              : String(localized: "surfaces.widget.kcalLeft.full \(value)")
    }
}

/// Une ligne « métrique » : icône, libellé, « valeur / objectif », barre. Elle est toujours là, même sans donnée.
/// `value` nil : rien de mesuré, la ligne montre « — » (jamais un zéro) et VoiceOver dit « pas encore noté ».
struct MetricLine: View {
    let titleKey: LocalizedStringKey
    let systemImage: String
    let value: String?
    var goal: String?
    var fraction: Double?
    let fill: Color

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
                    .frame(width: 16)
                    .widgetAccentable()
                    .accessibilityHidden(true)
                Text(titleKey)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .foregroundStyle(WidgetPalette.ink2)
                Spacer(minLength: 4)
                HStack(spacing: 3) {
                    Text(verbatim: value ?? "—")
                        .foregroundStyle(value == nil ? WidgetPalette.ink2 : WidgetPalette.ink)
                        .contentTransition(.numericText())
                    if let goal {
                        Text(verbatim: "/ " + goal)
                            .fontWeight(.semibold)
                            .foregroundStyle(WidgetPalette.ink2)
                    }
                }
                .monospacedDigit()
                .layoutPriority(1)
                .accessibilityHidden(value == nil)
            }
            .font(.caption.weight(.bold))
            .lineLimit(1)
            .minimumScaleFactor(0.75)
            if let fraction {
                WidgetBar(fraction: fraction, color: fill, height: 5)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

struct WaterLine: View {
    let snapshot: WidgetSnapshot

    var body: some View {
        MetricLine(titleKey: "surfaces.widget.water.title", systemImage: "drop.fill",
                   value: snapshot.waterGoalLiters == nil ? WidgetFormat.liters(snapshot.waterLiters ?? 0)
                                                          : WidgetFormat.decimal(snapshot.waterLiters ?? 0),
                   goal: snapshot.waterGoalLiters.map(WidgetFormat.liters),
                   fraction: snapshot.waterFraction ?? 0, fill: WidgetPalette.skyFill)
    }
}

/// Les pas du jour : « — » tant qu'aucun pas n'est arrivé (la base garde 0).
struct StepsLine: View {
    let snapshot: WidgetSnapshot

    var body: some View {
        MetricLine(titleKey: "surfaces.widget.steps.title", systemImage: "figure.walk",
                   value: snapshot.measuredSteps.map { WidgetFormat.whole($0).formatted() },
                   goal: snapshot.stepsGoal.map { WidgetFormat.whole($0).formatted() },
                   fraction: snapshot.stepsFraction ?? 0, fill: WidgetPalette.skyFill)
    }
}

/// Les protéines : « 0 » tant que rien n'est noté, comme dans l'app.
struct ProteinLine: View {
    let snapshot: WidgetSnapshot

    var body: some View {
        MetricLine(titleKey: "surfaces.widget.protein.title", systemImage: "bolt.fill",
                   value: snapshot.proteinGoalGrams == nil ? WidgetFormat.grams(snapshot.proteinGrams ?? 0)
                                                           : WidgetFormat.whole(snapshot.proteinGrams ?? 0).formatted(),
                   goal: snapshot.proteinGoalGrams.map(WidgetFormat.grams),
                   fraction: snapshot.proteinFraction ?? 0, fill: WidgetPalette.coralFill)
    }
}

/// Le poids du jour ; sans pesée, « — » et un lien vers la pesée (jamais « 0 kg »).
struct WeightLine: View {
    let snapshot: WidgetSnapshot

    var body: some View {
        if let weight = snapshot.measuredWeightKg {
            MetricLine(titleKey: "surfaces.widget.weight.title", systemImage: "scalemass.fill",
                       value: WidgetFormat.kilograms(weight), fill: WidgetPalette.violet)
        } else {
            Link(destination: DeepLink.weight.url) {
                MetricLine(titleKey: "surfaces.widget.weight.title", systemImage: "scalemass.fill",
                           value: nil, fill: WidgetPalette.violet)
            }
            .accessibilityHint(Text("surfaces.widget.weight.add.hint"))
        }
    }
}

/// La prochaine action, la même carte quelle que soit l'action : la mascotte dans la pose qui va avec,
/// « Maintenant » (ou « Nouvelle journée »), puis quoi faire.
struct NextActionCard: View {
    let snapshot: WidgetSnapshot

    var body: some View {
        Link(destination: snapshot.nextAction.link.url) {
            HStack(spacing: 6) {
                WidgetMascotImage(mascot: snapshot.mascot, size: 32, symbol: snapshot.nextAction.symbolName)
                VStack(alignment: .leading, spacing: 0) {
                    Text(snapshot.isNewDay ? LocalizedStringKey("surfaces.widget.stale.title") : LocalizedStringKey("surfaces.widget.next.now"))
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(WidgetPalette.ink2)
                    Text(snapshot.nextAction.titleKey)
                        .font(.caption.weight(.heavy))
                        .foregroundStyle(WidgetPalette.violetText)
                        .widgetAccentable()
                }
                .lineLimit(1)
                .minimumScaleFactor(0.75)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 8)
            .frame(maxWidth: .infinity, minHeight: ActionBar.height)
            .widgetTile(WidgetPalette.foodButton)
        }
        .accessibilityElement(children: .combine)
    }
}

/// Le bas des widgets moyen et grand : la prochaine action, et un verre d'eau d'un tap.
struct ActionBar: View {
    static let height: CGFloat = 38
    let snapshot: WidgetSnapshot

    var body: some View {
        HStack(spacing: 8) {
            NextActionCard(snapshot: snapshot)
            AddWaterButton(height: Self.height)
        }
    }
}

/// Petit : les calories, l'eau et son bouton.
struct SmallToday: View {
    let snapshot: WidgetSnapshot

    var body: some View {
        let reading = EnergyReading(snapshot)
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 6) {
                VStack(alignment: .leading, spacing: 0) {
                    if snapshot.isNewDay {
                        Text("surfaces.widget.stale.title")
                            .font(.headline.weight(.heavy))
                            .foregroundStyle(WidgetPalette.ink)
                            .lineLimit(2)
                    } else {
                        Text(WidgetFormat.whole(reading.value), format: .number)
                            .font(.system(.title, design: .rounded).weight(.black))
                            .monospacedDigit()
                            .foregroundStyle(WidgetPalette.ink)
                            .lineLimit(1)
                            .widgetAccentable()
                            .rollingNumber(reading.value)
                        Text(reading.caption)
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(reading.isOver ? WidgetPalette.coral : WidgetPalette.ink2)
                            .lineLimit(1)
                    }
                }
                .minimumScaleFactor(0.6)
                Spacer(minLength: 0)
                ZStack {
                    WidgetRing(fraction: snapshot.kcalFraction ?? 0,
                               color: snapshot.isOverKcal ? WidgetPalette.coralFill : WidgetPalette.violet, lineWidth: 5)
                    WidgetMascotImage(mascot: snapshot.isNewDay ? .hello : snapshot.mascot, size: 32, symbol: "flame.fill")
                }
                .frame(width: 50, height: 50)
            }
            .accessibilityElement(children: .combine)
            Spacer(minLength: 6)
            WaterLine(snapshot: snapshot)
            Spacer(minLength: 6)
            AddWaterButton(expands: true)
        }
    }
}

/// Moyen : l'anneau, les trois mesures du jour, puis quoi faire. Rien ne disparaît quand une donnée manque.
struct MediumToday: View {
    let snapshot: WidgetSnapshot

    var body: some View {
        VStack(spacing: 8) {
            GeometryReader { geometry in
                HStack(spacing: 14) {
                    EnergyDial(snapshot: snapshot, size: geometry.size.height)
                    VStack(spacing: 0) {
                        WaterLine(snapshot: snapshot)
                        Spacer(minLength: 0)
                        StepsLine(snapshot: snapshot)
                        Spacer(minLength: 0)
                        ProteinLine(snapshot: snapshot)
                    }
                }
            }
            ActionBar(snapshot: snapshot)
        }
    }
}

/// Grand : l'énergie en vedette et le détail de la journée, les trois mesures, puis quoi faire.
struct LargeToday: View {
    let snapshot: WidgetSnapshot

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            WidgetHeader(titleKey: "surfaces.widget.day.title", systemImage: "sparkles", color: WidgetPalette.violetText)
            Spacer(minLength: 8)
            HStack(spacing: 16) {
                EnergyDial(snapshot: snapshot, size: 124, lineWidth: 11)
                VStack(spacing: 0) {
                    MetricLine(titleKey: "surfaces.widget.eaten.title", systemImage: "fork.knife",
                               value: WidgetFormat.whole(snapshot.kcalIn ?? 0).formatted(), fill: WidgetPalette.violet)
                    Spacer(minLength: 0)
                    if let goal = snapshot.kcalGoal {
                        MetricLine(titleKey: "surfaces.widget.goal.title", systemImage: "target",
                                   value: WidgetFormat.whole(goal).formatted(), fill: WidgetPalette.violet)
                        Spacer(minLength: 0)
                    }
                    MetricLine(titleKey: "surfaces.widget.carbs.title", systemImage: "leaf.fill",
                               value: WidgetFormat.grams(snapshot.carbsGrams ?? 0), fill: WidgetPalette.skyFill)
                    Spacer(minLength: 0)
                    MetricLine(titleKey: "surfaces.widget.fat.title", systemImage: "drop.halffull",
                               value: WidgetFormat.grams(snapshot.fatGrams ?? 0), fill: WidgetPalette.amberFill)
                    Spacer(minLength: 0)
                    WeightLine(snapshot: snapshot)
                }
                .padding(.vertical, 6)
            }
            .frame(height: 124)
            Spacer(minLength: 8)
            WaterLine(snapshot: snapshot)
            Spacer(minLength: 6)
            StepsLine(snapshot: snapshot)
            Spacer(minLength: 6)
            ProteinLine(snapshot: snapshot)
            Spacer(minLength: 8)
            ActionBar(snapshot: snapshot)
        }
    }
}
