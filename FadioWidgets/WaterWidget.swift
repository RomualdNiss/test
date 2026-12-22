import SwiftUI
import WidgetKit
import AppIntents
import FadioFeatures

/// Widget Eau (petit, et rond sur l'écran verrouillé) : l'eau du jour, et un verre ou une gourde d'un tap, sans ouvrir l'app.
struct WaterWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: FadioShared.WidgetKind.water, provider: SnapshotProvider()) { entry in
            WaterWidgetView(entry: entry)
                .containerBackground(for: .widget) {
                    ZStack {
                        WidgetPalette.surface
                        WaterFill(fraction: entry.isCurrent ? entry.snapshot?.waterFraction ?? 0 : 0)
                    }
                }
        }
        .configurationDisplayName("surfaces.widget.water.name")
        .description("surfaces.widget.water.description")
        .supportedFamilies([.systemSmall, .accessoryCircular])
    }
}

/// L'eau qui monte dans le widget, jusqu'en haut quand l'objectif est atteint.
struct WaterFill: View {
    let fraction: Double

    var body: some View {
        GeometryReader { geometry in
            VStack(spacing: 0) {
                Spacer(minLength: 0)
                WaterSurface()
                    .fill(WidgetPalette.skyFill.opacity(0.22))
                    .frame(height: geometry.size.height * min(max(fraction, 0.04), 1))
            }
        }
        .animation(WidgetMotion.fill, value: fraction)
        .accessibilityHidden(true)
    }
}

/// Un plein dont le bord du haut ondule.
private struct WaterSurface: Shape {
    func path(in rect: CGRect) -> Path {
        let wave = min(6, rect.height / 2)
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.minY + wave))
        path.addCurve(to: CGPoint(x: rect.maxX, y: rect.minY + wave),
                      control1: CGPoint(x: rect.width * 0.35, y: rect.minY - wave),
                      control2: CGPoint(x: rect.width * 0.65, y: rect.minY + wave * 3))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.minX, y: rect.maxY))
        path.closeSubpath()
        return path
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
                    .rollingNumber(snapshot.waterLiters ?? 0)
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
                    .rollingNumber(snapshot.waterLiters ?? 0)
                if let goal = snapshot.waterGoalLiters {
                    Text("surfaces.widget.waterGoal \(WidgetFormat.liters(goal))")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(WidgetPalette.ink2)
                }
            }
            .accessibilityElement(children: .combine)
            .accessibilityLabel(Text("surfaces.widget.water.a11y \(WidgetFormat.liters(snapshot.waterLiters ?? 0))"))
            WidgetBar(fraction: snapshot.waterFraction ?? 0, color: WidgetPalette.skyFill, height: 6)
            HStack(spacing: 6) {
                VesselButton(titleKey: "today.water.vessel.glass", vessel: .glass)
                VesselButton(titleKey: "today.water.vessel.flask", vessel: .flask)
            }
            .padding(.top, 2)
        }
    }
}

/// Un récipient de l'écran Eau, en bouton : « Verre 250 ml ».
struct VesselButton: View {
    let titleKey: LocalizedStringKey
    let vessel: WaterVessel

    var body: some View {
        WaterTap(milliliters: vessel.milliliters) {
            VStack(spacing: 0) {
                Text(titleKey)
                    .font(.caption2.weight(.heavy))
                Text("surfaces.widget.water.amount \(vessel.milliliters)")
                    .font(.caption2.weight(.semibold).monospacedDigit())
            }
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .frame(maxWidth: .infinity, minHeight: 36)
        }
    }
}
