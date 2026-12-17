import SwiftUI
import WidgetKit
import AppIntents
import FadioFeatures

/// Widget Aujourd'hui (petit, moyen) : énergie restante selon l'API, eau avec bouton +250 ml, prochaine action.
struct TodayWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: FadioShared.WidgetKind.today, provider: SnapshotProvider()) { entry in
            TodayWidgetView(entry: entry)
                .containerBackground(WidgetPalette.surface, for: .widget)
        }
        .configurationDisplayName("surfaces.widget.today.name")
        .description("surfaces.widget.today.description")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

struct TodayWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: SnapshotEntry

    var body: some View {
        if let snapshot = entry.snapshot, entry.isCurrent {
            switch family {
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

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let remaining = snapshot.kcalRemaining {
                Text(WidgetFormat.whole(abs(remaining)), format: .number)
                    .font(.system(.title, design: .rounded).weight(.bold))
                    .minimumScaleFactor(0.6)
                    .lineLimit(1)
                Text(remaining >= 0 ? LocalizedStringKey("surfaces.widget.kcalLeft") : LocalizedStringKey("surfaces.widget.kcalOver"))
                    .font(.caption)
                    .foregroundStyle(remaining >= 0 ? Color.secondary : WidgetPalette.coral)
            } else if let kcalIn = snapshot.kcalIn {
                Text(WidgetFormat.whole(kcalIn), format: .number)
                    .font(.system(.title, design: .rounded).weight(.bold))
                    .minimumScaleFactor(0.6)
                    .lineLimit(1)
                Text("surfaces.widget.kcalEaten")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                Text("surfaces.widget.noEnergy")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

/// La jauge d'énergie (part de l'objectif du jour atteinte).
struct EnergyRing: View {
    let snapshot: WidgetSnapshot

    var body: some View {
        let fraction = WidgetSnapshot.fraction(snapshot.kcalIn, of: snapshot.kcalGoal) ?? 0
        ZStack {
            Circle().stroke(WidgetPalette.accent.opacity(0.2), lineWidth: 6)
            Circle()
                .trim(from: 0, to: fraction)
                .stroke(snapshot.kcalStatus == "over" ? WidgetPalette.coral : WidgetPalette.accent,
                        style: StrokeStyle(lineWidth: 6, lineCap: .round))
                .rotationEffect(.degrees(-90))
            Image(systemName: "flame.fill")
                .font(.caption)
                .foregroundStyle(WidgetPalette.accent)
        }
        .accessibilityHidden(true)
    }
}

/// L'eau du jour et le bouton +250 ml (exécuté dans l'app, fonctionne hors ligne).
struct WaterRow: View {
    let snapshot: WidgetSnapshot

    var body: some View {
        HStack(spacing: 6) {
            VStack(alignment: .leading, spacing: 0) {
                Label {
                    Text(verbatim: WidgetFormat.liters(snapshot.waterLiters ?? 0))
                        .font(.subheadline.weight(.semibold))
                } icon: {
                    Image(systemName: "drop.fill")
                        .foregroundStyle(WidgetPalette.sky)
                }
                if let goal = snapshot.waterGoalLiters {
                    Text("surfaces.widget.waterGoal \(WidgetFormat.liters(goal))")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
            .accessibilityElement(children: .combine)
            .accessibilityLabel(Text("surfaces.widget.water.a11y \(WidgetFormat.liters(snapshot.waterLiters ?? 0))"))
            Spacer(minLength: 0)
            Button(intent: SurfaceAddWaterIntent(milliliters: 250)) {
                Text("surfaces.widget.addWater")
                    .font(.caption.weight(.bold))
            }
            .buttonStyle(.borderedProminent)
            .tint(WidgetPalette.sky)
            .accessibilityLabel(Text("surfaces.widget.addWater.a11y"))
        }
    }
}

struct SmallToday: View {
    let snapshot: WidgetSnapshot

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .top) {
                EnergySummary(snapshot: snapshot)
                Spacer(minLength: 4)
                EnergyRing(snapshot: snapshot)
                    .frame(width: 30, height: 30)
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
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .top) {
                    EnergySummary(snapshot: snapshot)
                    Spacer(minLength: 4)
                    EnergyRing(snapshot: snapshot)
                        .frame(width: 34, height: 34)
                }
                Spacer(minLength: 0)
                WaterRow(snapshot: snapshot)
            }
            Divider()
            VStack(alignment: .leading, spacing: 8) {
                if let steps = snapshot.steps {
                    Label {
                        Text("surfaces.widget.steps \(WidgetFormat.whole(steps))")
                    } icon: {
                        Image(systemName: "figure.walk")
                            .foregroundStyle(WidgetPalette.success)
                    }
                    .font(.caption)
                }
                if let protein = snapshot.proteinGrams {
                    Label {
                        Text("surfaces.widget.protein \(WidgetFormat.whole(protein))")
                    } icon: {
                        Image(systemName: "bolt.fill")
                            .foregroundStyle(WidgetPalette.coral)
                    }
                    .font(.caption)
                }
                Spacer(minLength: 0)
                Link(destination: snapshot.nextAction.link.url) {
                    Label(snapshot.nextAction.titleKey, systemImage: snapshot.nextAction.symbolName)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(WidgetPalette.accent)
                        .lineLimit(2)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}
