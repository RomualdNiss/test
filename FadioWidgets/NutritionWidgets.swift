import SwiftUI
import WidgetKit
import FadioFeatures

/// Widget Calories (petit) : l'anneau clair de la carte énergie, avec ce qui reste au centre.
struct CaloriesWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: FadioShared.WidgetKind.calories, provider: SnapshotProvider()) { entry in
            CaloriesWidgetView(entry: entry)
                .containerBackground(WidgetPalette.surface, for: .widget)
        }
        .configurationDisplayName("surfaces.widget.calories.name")
        .description("surfaces.widget.calories.description")
        .supportedFamilies([.systemSmall])
    }
}

struct CaloriesWidgetView: View {
    let entry: SnapshotEntry

    var body: some View {
        if let snapshot = entry.snapshot, entry.isCurrent {
            CaloriesSmall(snapshot: snapshot)
                .widgetURL(DeepLink.nutrition.url)
        } else {
            WidgetEmptyState(entry: entry)
                .widgetURL(DeepLink.today.url)
        }
    }
}

struct CaloriesSmall: View {
    let snapshot: WidgetSnapshot

    var body: some View {
        VStack(spacing: 6) {
            HStack {
                WidgetHeader(titleKey: "surfaces.widget.energy.title", systemImage: "flame.fill", color: WidgetPalette.violetText)
                Spacer(minLength: 0)
            }
            ZStack {
                WidgetRing(fraction: snapshot.kcalFraction ?? 0,
                           color: snapshot.isOverKcal ? WidgetPalette.coralFill : WidgetPalette.violet, lineWidth: 10)
                VStack(spacing: 0) {
                    Text(verbatim: number)
                        .font(.system(.title2, design: .rounded).weight(.black))
                        .monospacedDigit()
                        .foregroundStyle(WidgetPalette.ink)
                        .widgetAccentable()
                        .rollingNumber(snapshot.kcalRemaining ?? snapshot.kcalIn ?? 0)
                    Text(caption)
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(snapshot.isOverKcal ? WidgetPalette.coral : WidgetPalette.ink2)
                }
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .padding(16)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            if let eaten = snapshot.kcalIn, let goal = snapshot.kcalGoal {
                Text("surfaces.widget.calories.eatenOf \(WidgetFormat.whole(eaten)) \(WidgetFormat.whole(goal))")
                    .font(.caption2.weight(.semibold).monospacedDigit())
                    .foregroundStyle(WidgetPalette.ink2)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private var number: String {
        guard let value = snapshot.kcalRemaining ?? snapshot.kcalIn else { return "—" }
        return WidgetFormat.whole(abs(value)).formatted()
    }

    private var caption: LocalizedStringKey {
        guard let remaining = snapshot.kcalRemaining else {
            return snapshot.kcalIn == nil ? "surfaces.widget.noEnergy" : "surfaces.widget.kcalEaten"
        }
        return remaining >= 0 ? "surfaces.widget.kcalLeft" : "surfaces.widget.kcalOver"
    }
}

/// Widget Macros (petit : trois barres ; moyen : trois anneaux ; écran verrouillé : ce qu'il reste, ou les protéines).
struct MacrosWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: FadioShared.WidgetKind.macros, provider: SnapshotProvider()) { entry in
            MacrosWidgetView(entry: entry)
                .containerBackground(WidgetPalette.surface, for: .widget)
        }
        .configurationDisplayName("surfaces.widget.macros.name")
        .description("surfaces.widget.macros.description")
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryRectangular, .accessoryCircular])
    }
}

struct MacrosWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: SnapshotEntry

    var body: some View {
        if let snapshot = entry.snapshot, entry.isCurrent {
            Group {
                switch family {
                case .systemMedium: MacrosMedium(snapshot: snapshot)
                case .accessoryRectangular: MacrosLock(snapshot: snapshot)
                case .accessoryCircular: ProteinLock(snapshot: snapshot)
                default: MacrosSmall(snapshot: snapshot)
                }
            }
            .widgetURL(DeepLink.nutrition.url)
        } else if family == .accessoryCircular {
            ZStack {
                AccessoryWidgetBackground()
                Image(systemName: "chart.pie.fill")
                    .font(.title3)
                    .accessibilityLabel(Text("surfaces.widget.macros.title"))
            }
            .widgetURL(DeepLink.today.url)
        } else {
            WidgetEmptyState(entry: entry)
                .widgetURL(DeepLink.today.url)
        }
    }
}

/// Une macro du jour : ses grammes, son objectif et sa teinte (mêmes couleurs que dans l'app).
struct WidgetMacro: Identifiable {
    let id: Int
    let titleKey: LocalizedStringKey
    let grams: Double?
    let goal: Double?
    let fraction: Double?
    let fill: Color

    static func all(_ snapshot: WidgetSnapshot) -> [WidgetMacro] {
        [
            WidgetMacro(id: 0, titleKey: "surfaces.widget.protein.title", grams: snapshot.proteinGrams, goal: snapshot.proteinGoalGrams,
                        fraction: snapshot.proteinFraction, fill: WidgetPalette.coralFill),
            WidgetMacro(id: 1, titleKey: "surfaces.widget.carbs.title", grams: snapshot.carbsGrams, goal: snapshot.carbsGoalGrams,
                        fraction: snapshot.carbsFraction, fill: WidgetPalette.skyFill),
            WidgetMacro(id: 2, titleKey: "surfaces.widget.fat.title", grams: snapshot.fatGrams, goal: snapshot.fatGoalGrams,
                        fraction: snapshot.fatFraction, fill: WidgetPalette.amberFill),
        ]
    }

    /// Rien de noté : « 0 g », comme dans l'app.
    var value: String { WidgetFormat.grams(grams ?? 0) }

    /// Ce qu'il reste ; « +12 g » une fois l'objectif dépassé ; sans objectif, ce qui est mangé.
    var left: String {
        guard let left = WidgetSnapshot.left(grams, of: goal) else { return value }
        return left >= 0 ? WidgetFormat.grams(left) : "+" + WidgetFormat.grams(-left)
    }
}

/// Écran verrouillé, rectangle : ce qu'il reste de chaque macro (« +12 g » au-delà de l'objectif).
struct MacrosLock: View {
    let snapshot: WidgetSnapshot

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            Text("surfaces.widget.macros.left")
                .font(.caption2.weight(.heavy))
                .widgetAccentable()
            Grid(alignment: .leading, horizontalSpacing: 6, verticalSpacing: 1) {
                ForEach(WidgetMacro.all(snapshot)) { macro in
                    GridRow {
                        Text(macro.titleKey)
                            .minimumScaleFactor(0.8)
                        LockBar(fraction: macro.fraction ?? 0)
                        Text(verbatim: macro.left)
                            .fontWeight(.heavy)
                            .monospacedDigit()
                            .gridColumnAlignment(.trailing)
                            .contentTransition(.numericText())
                    }
                }
            }
            .font(.caption2.weight(.semibold))
        }
        .lineLimit(1)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

/// Une barre pour l'écran verrouillé, où iOS impose sa teinte : seules les opacités comptent.
struct LockBar: View {
    let fraction: Double

    var body: some View {
        GeometryReader { geometry in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.primary.opacity(0.25))
                Capsule()
                    .fill(Color.primary)
                    .frame(width: max(4, geometry.size.width * min(max(fraction, 0), 1)))
                    .opacity(fraction > 0 ? 1 : 0)
                    .widgetAccentable()
                    .animation(WidgetMotion.fill, value: fraction)
            }
            .frame(height: 4)
            .frame(maxHeight: .infinity)
        }
        .frame(minWidth: 24, maxHeight: 12)
        .accessibilityHidden(true)
    }
}

/// Écran verrouillé, rond : les protéines du jour.
struct ProteinLock: View {
    let snapshot: WidgetSnapshot

    var body: some View {
        let grams = snapshot.proteinGrams ?? 0
        Gauge(value: snapshot.proteinFraction ?? 0) {
            Image(systemName: "bolt.fill")
        } currentValueLabel: {
            Text(WidgetFormat.whole(grams), format: .number)
                .rollingNumber(grams)
        }
        .gaugeStyle(.accessoryCircular)
        .widgetAccentable()
        .accessibilityLabel(Text("surfaces.widget.protein \(WidgetFormat.whole(grams))"))
    }
}

struct MacrosSmall: View {
    let snapshot: WidgetSnapshot

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            WidgetHeader(titleKey: "surfaces.widget.macros.title", systemImage: "chart.pie.fill", color: WidgetPalette.violetText)
            Spacer(minLength: 0)
            ForEach(WidgetMacro.all(snapshot)) { macro in
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 4) {
                        Text(macro.titleKey)
                            .foregroundStyle(WidgetPalette.ink2)
                        Spacer(minLength: 2)
                        Text(verbatim: macro.value).contentTransition(.numericText())
                            .monospacedDigit()
                            .foregroundStyle(WidgetPalette.ink)
                    }
                    .font(.caption.weight(.bold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    WidgetBar(fraction: macro.fraction ?? 0, color: macro.fill, height: 6)
                }
                .accessibilityElement(children: .combine)
            }
        }
    }
}

struct MacrosMedium: View {
    let snapshot: WidgetSnapshot

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                WidgetHeader(titleKey: "surfaces.widget.macros.title", systemImage: "chart.pie.fill", color: WidgetPalette.violetText)
                Spacer(minLength: 0)
                if let remaining = snapshot.kcalRemaining, remaining >= 0 {
                    Text("surfaces.widget.macros.kcalLeft \(WidgetFormat.whole(remaining))")
                        .font(.caption2.weight(.bold).monospacedDigit())
                        .foregroundStyle(WidgetPalette.ink2)
                }
            }
            HStack(spacing: 10) {
                ForEach(WidgetMacro.all(snapshot)) { macro in
                    VStack(spacing: 4) {
                        ZStack {
                            WidgetRing(fraction: macro.fraction ?? 0, color: macro.fill, lineWidth: 7)
                            Text(verbatim: macro.value).contentTransition(.numericText())
                                .font(.system(.subheadline, design: .rounded).weight(.black))
                                .monospacedDigit()
                                .foregroundStyle(WidgetPalette.ink)
                                .lineLimit(1)
                                .minimumScaleFactor(0.6)
                                .padding(10)
                        }
                        .frame(maxHeight: 74)
                        Text(macro.titleKey)
                            .font(.caption2.weight(.bold))
                            .foregroundStyle(WidgetPalette.ink)
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                        if let goal = macro.goal, goal > 0 {
                            Text("surfaces.widget.waterGoal \(WidgetFormat.grams(goal))")
                                .font(.caption2.weight(.medium))
                                .foregroundStyle(WidgetPalette.ink2)
                                .lineLimit(1)
                                .minimumScaleFactor(0.7)
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .accessibilityElement(children: .combine)
                }
            }
        }
    }
}
