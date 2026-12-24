import AppIntents
import SwiftUI
import WidgetKit
import FadioFeatures

/// Widget Repas rapide (petit : trois aliments ; moyen : six) : ce que tu manges souvent, ajouté d'un tap
/// avec ta portion habituelle, au repas du moment, sans ouvrir l'app.
struct QuickMealsWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: FadioShared.WidgetKind.meals, provider: QuickMealsProvider()) { entry in
            QuickMealsView(entry: entry)
                .themedWidget()
        }
        .configurationDisplayName("surfaces.widget.meals.name")
        .description("surfaces.widget.meals.description")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

struct QuickMealsEntry: TimelineEntry {
    let date: Date
    /// Nil tant que l'app n'a rien déposé (pas connecté, première installation).
    let snapshot: QuickFoodsSnapshot?

    static var sample: QuickMealsEntry {
        let foods = [
            QuickFood(foodID: 1, name: String(localized: "surfaces.widget.meals.sample.skyr"), grams: 150, kcal: 95),
            QuickFood(foodID: 2, name: String(localized: "surfaces.widget.meals.sample.banana"), grams: 110, kcal: 98),
            QuickFood(foodID: 3, name: String(localized: "surfaces.widget.meals.sample.oats"), grams: 60, kcal: 225),
            QuickFood(foodID: 4, name: String(localized: "surfaces.widget.meals.sample.chicken"), grams: 150, kcal: 225),
            QuickFood(foodID: 5, name: String(localized: "surfaces.widget.meals.sample.rice"), grams: 180, kcal: 234),
            QuickFood(foodID: 6, name: String(localized: "surfaces.widget.meals.sample.apple"), grams: 150, kcal: 78),
        ]
        return QuickMealsEntry(date: .now, snapshot: QuickFoodsSnapshot(foods: foods))
    }
}

struct QuickMealsProvider: TimelineProvider {
    func placeholder(in context: Context) -> QuickMealsEntry { .sample }

    func getSnapshot(in context: Context, completion: @escaping (QuickMealsEntry) -> Void) {
        completion(context.isPreview ? .sample : QuickMealsEntry(date: .now, snapshot: Self.load()))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<QuickMealsEntry>) -> Void) {
        let now = Date()
        let snapshot = Self.load()
        var entries = [QuickMealsEntry(date: now, snapshot: snapshot)]
        // « Skyr ajouté » s'efface au bout de quelques minutes.
        if let added = snapshot?.added(at: now) {
            entries.append(QuickMealsEntry(date: added.at.addingTimeInterval(QuickFoodsSnapshot.addedDuration), snapshot: snapshot))
        }
        completion(Timeline(entries: entries, policy: .never))
    }

    private static func load() -> QuickFoodsSnapshot? {
        FadioShared.containerURL.flatMap { QuickFoodsSnapshot.file(in: $0).load() }
    }
}

struct QuickMealsView: View {
    @Environment(\.widgetFamily) private var family
    let entry: QuickMealsEntry

    var body: some View {
        Group {
            if let snapshot = entry.snapshot {
                if snapshot.foods.isEmpty {
                    WidgetMessage(titleKey: "surfaces.widget.meals.empty.title", messageKey: "surfaces.widget.meals.empty.message", mascot: .apple)
                } else {
                    QuickMealsGrid(snapshot: snapshot, date: entry.date, columns: family == .systemMedium ? 2 : 1)
                }
            } else {
                WidgetMessage(titleKey: "surfaces.widget.empty.title", messageKey: "surfaces.widget.meals.signedOut", mascot: .apple)
            }
        }
        .widgetURL(DeepLink.meal(slotKey: nil, query: nil).url)
    }
}

/// Trois lignes d'aliments, sur une ou deux colonnes. S'il en manque, une case « Ajouter » et des cases plus hautes : pas de trou.
struct QuickMealsGrid: View {
    let snapshot: QuickFoodsSnapshot
    let date: Date
    let columns: Int

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Group {
                if let added = snapshot.added(at: date) {
                    HStack(spacing: 4) {
                        Image(systemName: "checkmark.circle.fill")
                            .accessibilityHidden(true)
                        Text("surfaces.widget.meals.added \(added.name)")
                            .lineLimit(1)
                    }
                    .font(.caption2.weight(.heavy))
                    .foregroundStyle(WidgetPalette.success)
                    .transition(.push(from: .bottom))
                } else {
                    WidgetHeader(titleKey: "surfaces.widget.meals.name", systemImage: "fork.knife", color: WidgetPalette.violetText)
                        .transition(.push(from: .top))
                }
            }
            .animation(WidgetMotion.fill, value: snapshot.added(at: date))
            HStack(spacing: 6) {
                ForEach(0..<columns, id: \.self) { column in
                    VStack(spacing: 5) {
                        ForEach(Self.cells(foods: snapshot.foods.count, columns: columns, column: column), id: \.self) { index in
                            if index < snapshot.foods.count {
                                FoodTap(food: snapshot.foods[index])
                            } else {
                                AddFoodTile()
                            }
                        }
                    }
                }
            }
        }
    }
}

extension QuickMealsGrid {
    /// Les cases d'une colonne : les aliments, puis une case « Ajouter » (index = nombre d'aliments) s'il reste de la place.
    static func cells(foods: Int, columns: Int, column: Int) -> Range<Int> {
        let count = min(foods + 1, columns * 3)
        let rows = (count + columns - 1) / columns
        return min(column * rows, count)..<min((column + 1) * rows, count)
    }
}

/// « Ajouter un aliment » : ouvre l'ajout dans l'app.
private struct AddFoodTile: View {
    var body: some View {
        Link(destination: DeepLink.meal(slotKey: nil, query: nil).url) {
            Label("surfaces.widget.meals.more", systemImage: "plus")
                .font(.caption.weight(.heavy))
                .foregroundStyle(WidgetPalette.violetText)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .padding(.horizontal, 9)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .overlay {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(WidgetPalette.violet.opacity(0.45), style: StrokeStyle(lineWidth: 1.5, dash: [5, 4]))
                }
        }
    }
}

/// Un aliment en bouton : son nom, sa portion et ses calories. La coche apparaît à l'instant du tap.
struct FoodTap: View {
    let food: QuickFood

    var body: some View {
        Toggle(isOn: false, intent: SurfaceAddFoodIntent(foodID: food.id)) {
            VStack(alignment: .leading, spacing: 0) {
                Text(verbatim: food.name)
                    .font(.caption.weight(.heavy))
                    .foregroundStyle(WidgetPalette.ink)
                Text(verbatim: detail)
                    .font(.caption2.weight(.semibold).monospacedDigit())
                    .foregroundStyle(WidgetPalette.ink2)
            }
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            .padding(.horizontal, 9)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        }
        .toggleStyle(InstantTapStyle(ink: WidgetPalette.ink, fill: WidgetPalette.foodButton, done: WidgetPalette.foodDone))
        .widgetAccentable()
        .accessibilityLabel(Text("surfaces.widget.meals.add \(food.name)"))
        .accessibilityValue(Text(verbatim: detail))
        .accessibilityRemoveTraits(.isToggle)
        .accessibilityAddTraits(.isButton)
    }

    private var detail: String {
        let grams = WidgetFormat.grams(food.grams)
        guard let kcal = food.kcal else { return grams }
        return String(localized: "surfaces.widget.meals.detail \(grams) \(WidgetFormat.whole(kcal))")
    }
}
