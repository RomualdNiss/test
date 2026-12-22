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

/// Widget Macros (petit : trois barres ; moyen : trois anneaux).
struct MacrosWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: FadioShared.WidgetKind.macros, provider: SnapshotProvider()) { entry in
            MacrosWidgetView(entry: entry)
                .containerBackground(WidgetPalette.surface, for: .widget)
        }
        .configurationDisplayName("surfaces.widget.macros.name")
        .description("surfaces.widget.macros.description")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

struct MacrosWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: SnapshotEntry

    var body: some View {
        if let snapshot = entry.snapshot, entry.isCurrent {
            Group {
                if family == .systemMedium { MacrosMedium(snapshot: snapshot) } else { MacrosSmall(snapshot: snapshot) }
            }
            .widgetURL(DeepLink.nutrition.url)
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
                        Text(verbatim: macro.value)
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
                            Text(verbatim: macro.value)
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
