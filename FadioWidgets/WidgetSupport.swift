import SwiftUI
import WidgetKit
import FadioFeatures

/// Une entrée de la frise des widgets : l'instantané déposé par l'app, et s'il est d'aujourd'hui.
struct SnapshotEntry: TimelineEntry {
    let date: Date
    let snapshot: WidgetSnapshot?
    /// Faux quand l'instantané est d'un autre jour : le widget montre un état neutre.
    let isCurrent: Bool

    /// Exemple pour la galerie de widgets et les aperçus.
    static var sample: SnapshotEntry {
        var snapshot = WidgetSnapshot(day: DayKey(date: .now, timeZone: .current), timeZoneID: TimeZone.current.identifier,
                                      generatedAt: .now, nextAction: .drinkWater)
        snapshot.kcalIn = 1850
        snapshot.kcalGoal = 2380
        snapshot.kcalRemaining = 530
        snapshot.kcalStatus = "under"
        snapshot.waterLiters = 1.75
        snapshot.waterGoalLiters = 2.5
        snapshot.waterRemainingLiters = 0.75
        snapshot.steps = 7400
        snapshot.stepsGoal = 9000
        snapshot.proteinGrams = 120
        snapshot.proteinGoalGrams = 165
        return SnapshotEntry(date: .now, snapshot: snapshot, isCurrent: true)
    }
}

/// Lit l'instantané dans le groupe d'apps et prévoit un passage à l'état neutre à minuit (fuseau du profil).
struct SnapshotProvider: TimelineProvider {
    func placeholder(in context: Context) -> SnapshotEntry { .sample }

    func getSnapshot(in context: Context, completion: @escaping (SnapshotEntry) -> Void) {
        completion(context.isPreview ? .sample : Self.entry(at: .now))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<SnapshotEntry>) -> Void) {
        let now = Date()
        let entry = Self.entry(at: now)
        var entries = [entry]
        if let snapshot = entry.snapshot, entry.isCurrent, let midnight = Self.nextMidnight(after: now, for: snapshot) {
            entries.append(SnapshotEntry(date: midnight, snapshot: snapshot, isCurrent: false))
        }
        // L'app recharge les widgets après chaque écriture ; ceci n'est qu'un filet de sécurité.
        completion(Timeline(entries: entries, policy: .after(now.addingTimeInterval(30 * 60))))
    }

    static func entry(at date: Date) -> SnapshotEntry {
        guard let directory = FadioShared.containerURL,
              let snapshot = WidgetSnapshotStore(directory: directory).load() else {
            return SnapshotEntry(date: date, snapshot: nil, isCurrent: false)
        }
        return SnapshotEntry(date: date, snapshot: snapshot, isCurrent: snapshot.isCurrent(at: date))
    }

    static func nextMidnight(after date: Date, for snapshot: WidgetSnapshot) -> Date? {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: snapshot.timeZoneID) ?? .current
        return calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: date))
    }
}

/// La palette de l'app (contraste AA vérifié), recopiée ici : l'extension n'a pas le catalogue de couleurs.
enum WidgetPalette {
    static let accent = dynamic(light: 0x6D51C8, dark: 0x9F82FF)
    static let sky = dynamic(light: 0x196D95, dark: 0x5CC3F5)
    static let coral = dynamic(light: 0xA64C30, dark: 0xFF9A8C)
    static let success = dynamic(light: 0x047454, dark: 0x3FD19E)
    static let surface = dynamic(light: 0xF9F8FC, dark: 0x1C1B26)
    static let ink = dynamic(light: 0x2C314C, dark: 0xECEBF3)

    private static func dynamic(light: UInt32, dark: UInt32) -> Color {
        Color(UIColor { traits in
            color(traits.userInterfaceStyle == .dark ? dark : light)
        })
    }

    private static func color(_ hex: UInt32) -> UIColor {
        UIColor(red: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
                blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
    }
}

/// Formats des widgets (l'extension n'a pas les aides de l'app).
enum WidgetFormat {
    static func liters(_ value: Double) -> String {
        Measurement(value: value, unit: UnitVolume.liters)
            .formatted(.measurement(width: .abbreviated, usage: .asProvided,
                                    numberFormatStyle: .number.precision(.fractionLength(0...2))))
    }

    static func whole(_ value: Double) -> Int { Int(value.rounded()) }
}

/// Le texte de la prochaine action.
extension WidgetSnapshot.NextAction {
    var titleKey: LocalizedStringKey {
        switch self {
        case .resumeWorkout: return "surfaces.widget.next.resumeWorkout"
        case .weighIn: return "surfaces.widget.next.weighIn"
        case .drinkWater: return "surfaces.widget.next.drinkWater"
        case .logMeal: return "surfaces.widget.next.logMeal"
        case .allSet: return "surfaces.widget.next.allSet"
        }
    }

    var symbolName: String {
        switch self {
        case .resumeWorkout: return "dumbbell.fill"
        case .weighIn: return "scalemass.fill"
        case .drinkWater: return "drop.fill"
        case .logMeal: return "fork.knife"
        case .allSet: return "checkmark.circle.fill"
        }
    }
}

/// Ce qu'affiche un widget sans données du jour : pas connecté, ou nouvelle journée pas encore ouverte.
struct WidgetEmptyState: View {
    let entry: SnapshotEntry

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Image(systemName: "sun.max.fill")
                .foregroundStyle(WidgetPalette.accent)
                .accessibilityHidden(true)
            Text(entry.snapshot == nil ? LocalizedStringKey("surfaces.widget.empty.title")
                                       : LocalizedStringKey("surfaces.widget.stale.title"))
                .font(.headline)
            Text(entry.snapshot == nil ? LocalizedStringKey("surfaces.widget.empty.message")
                                       : LocalizedStringKey("surfaces.widget.stale.message"))
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}
