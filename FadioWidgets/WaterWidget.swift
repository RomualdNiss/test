import SwiftUI
import WidgetKit
import AppIntents
import FadioFeatures

/// Widget Eau (petit, et rond sur l'écran verrouillé) : l'eau du jour et +250 ml d'un tap, sans ouvrir l'app.
struct WaterWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: FadioShared.WidgetKind.water, provider: SnapshotProvider()) { entry in
            WaterWidgetView(entry: entry)
                .containerBackground(for: .widget) {
                    ZStack {
                        WidgetPalette.surface
                        WidgetPalette.skyFill.opacity(0.10)
                    }
                }
        }
        .configurationDisplayName("surfaces.widget.water.name")
        .description("surfaces.widget.water.description")
        .supportedFamilies([.systemSmall, .accessoryCircular])
    }
}

struct WaterWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: SnapshotEntry

    private var snapshot: WidgetSnapshot? { entry.isCurrent ? entry.snapshot : nil }

    var body: some View {
        switch family {
        case .accessoryCircular:
            circular
                .widgetURL(DeepLink.water(milliliters: nil).url)
        default:
            if let snapshot {
                small(snapshot)
                    .widgetURL(DeepLink.water(milliliters: nil).url)
            } else {
                WidgetEmptyState(entry: entry)
                    .widgetURL(DeepLink.today.url)
            }
        }
    }

    @ViewBuilder
    private var circular: some View {
        if let snapshot, let fraction = snapshot.waterFraction {
            Gauge(value: fraction) {
                Image(systemName: "drop.fill")
            } currentValueLabel: {
                Text(verbatim: WidgetFormat.liters(snapshot.waterLiters ?? 0))
                    .minimumScaleFactor(0.5)
            }
            .gaugeStyle(.accessoryCircular)
            .widgetAccentable()
            .accessibilityLabel(Text("surfaces.widget.water.a11y \(WidgetFormat.liters(snapshot.waterLiters ?? 0))"))
        } else {
            ZStack {
                AccessoryWidgetBackground()
                Image(systemName: "drop.fill")
                    .font(.title3)
                    .accessibilityLabel(Text("surfaces.widget.water.title"))
            }
        }
    }

    private func small(_ snapshot: WidgetSnapshot) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .top) {
                WidgetHeader(titleKey: "surfaces.widget.water.title", systemImage: "drop.fill", color: WidgetPalette.sky)
                Spacer(minLength: 0)
                if snapshot.nextAction == .drinkWater {
                    WidgetMascotImage(mascot: .hydrate, size: 36)
                }
            }
            Spacer(minLength: 0)
            VStack(alignment: .leading, spacing: 0) {
                Text(verbatim: WidgetFormat.liters(snapshot.waterLiters ?? 0))
                    .font(.system(.title, design: .rounded).weight(.black))
                    .monospacedDigit()
                    .foregroundStyle(WidgetPalette.ink)
                    .minimumScaleFactor(0.6)
                    .lineLimit(1)
                    .widgetAccentable()
                if let goal = snapshot.waterGoalLiters {
                    Text("surfaces.widget.waterGoal \(WidgetFormat.liters(goal))")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(WidgetPalette.ink2)
                }
            }
            .accessibilityElement(children: .combine)
            .accessibilityLabel(Text("surfaces.widget.water.a11y \(WidgetFormat.liters(snapshot.waterLiters ?? 0))"))
            WidgetBar(fraction: snapshot.waterFraction ?? 0, color: WidgetPalette.skyFill, height: 6)
            AddWaterButton(expands: true)
                .padding(.top, 2)
        }
    }
}
