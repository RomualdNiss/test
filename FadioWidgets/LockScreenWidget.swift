import SwiftUI
import WidgetKit
import FadioFeatures

/// Widgets de l'écran verrouillé : jauge d'énergie, résumé, ligne en tête.
struct LockScreenWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: FadioShared.WidgetKind.lockScreen, provider: SnapshotProvider()) { entry in
            LockScreenView(entry: entry)
                .containerBackground(.clear, for: .widget)
                .widgetURL(entry.isCurrent ? entry.snapshot?.nextAction.link.url ?? DeepLink.today.url : DeepLink.today.url)
        }
        .configurationDisplayName("surfaces.widget.lock.name")
        .description("surfaces.widget.lock.description")
        .supportedFamilies([.accessoryCircular, .accessoryRectangular, .accessoryInline])
    }
}

struct LockScreenView: View {
    @Environment(\.widgetFamily) private var family
    let entry: SnapshotEntry

    private var snapshot: WidgetSnapshot? { entry.isCurrent ? entry.snapshot : nil }

    var body: some View {
        switch family {
        case .accessoryCircular: circular
        case .accessoryRectangular: rectangular
        default: inline
        }
    }

    @ViewBuilder
    private var circular: some View {
        if let snapshot, let fraction = WidgetSnapshot.fraction(snapshot.kcalIn, of: snapshot.kcalGoal) {
            Gauge(value: fraction) {
                Image(systemName: "flame.fill")
            } currentValueLabel: {
                if let remaining = snapshot.kcalRemaining {
                    Text(WidgetFormat.whole(abs(remaining)), format: .number)
                } else {
                    Text(WidgetFormat.whole(snapshot.kcalIn ?? 0), format: .number)
                }
            }
            .gaugeStyle(.accessoryCircular)
            .rollingNumber(snapshot.kcalRemaining ?? snapshot.kcalIn ?? 0)
            .accessibilityLabel(Text(accessibilityText(snapshot)))
        } else {
            ZStack {
                AccessoryWidgetBackground()
                Image(systemName: "sun.max.fill")
                    .accessibilityLabel(Text("surfaces.widget.empty.title"))
            }
        }
    }

    @ViewBuilder
    private var rectangular: some View {
        if let snapshot {
            VStack(alignment: .leading, spacing: 2) {
                Text(accessibilityText(snapshot))
                    .font(.headline)
                    .widgetAccentable()
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    .contentTransition(.numericText())
                if let water = snapshot.waterLiters {
                    Label {
                        Text(verbatim: WidgetFormat.liters(water))
                    } icon: {
                        Image(systemName: "drop.fill")
                    }
                    .font(.caption)
                }
                Label(snapshot.nextAction.titleKey, systemImage: snapshot.nextAction.symbolName)
                    .font(.caption)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .combine)
        } else {
            WidgetEmptyState(entry: entry)
        }
    }

    @ViewBuilder
    private var inline: some View {
        if let snapshot {
            Text(accessibilityText(snapshot))
        } else {
            Text("surfaces.widget.empty.title")
        }
    }

    /// « 530 kcal restantes », « 120 kcal en trop » ou « 1850 kcal mangées ».
    private func accessibilityText(_ snapshot: WidgetSnapshot) -> LocalizedStringKey {
        if let remaining = snapshot.kcalRemaining {
            let value = WidgetFormat.whole(abs(remaining))
            return remaining >= 0 ? "surfaces.widget.kcalLeft.full \(value)" : "surfaces.widget.kcalOver.full \(value)"
        }
        return "surfaces.widget.kcalEaten.full \(WidgetFormat.whole(snapshot.kcalIn ?? 0))"
    }
}
