import SwiftUI
import FadioFeatures

/// Textes et petits composants partagés par les écrans de nutrition.
enum NutritionText {
    /// Le nom d'un moment de repas : libellé perso, sinon traduction du moment standard.
    static func slotName(_ key: String, slots: [MealSlot] = []) -> String {
        if let label = slots.first(where: { $0.key == key })?.label, !label.isEmpty { return label }
        switch key {
        case "breakfast": return String(localized: "nutrition.slot.breakfast")
        case "lunch": return String(localized: "nutrition.slot.lunch")
        case "dinner": return String(localized: "nutrition.slot.dinner")
        case "snack": return String(localized: "nutrition.slot.snack")
        default: return key
        }
    }

    static func kcal(_ value: Double) -> String {
        String(localized: "nutrition.kcal \(Format.whole(value))")
    }

    /// « P 30 g · G 45 g · L 12 g » (les valeurs absentes sont omises).
    static func macros(_ values: NutritionValues) -> String? {
        var parts: [String] = []
        if let protein = values.protein { parts.append(String(localized: "nutrition.macro.protein \(Format.grams(protein))")) }
        if let carbs = values.carbs { parts.append(String(localized: "nutrition.macro.carbs \(Format.grams(carbs))")) }
        if let fat = values.fat { parts.append(String(localized: "nutrition.macro.fat \(Format.grams(fat))")) }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    /// Le nom d'une unité de dose.
    static func unitName(_ unit: PortionUnit) -> String {
        switch unit {
        case .grams: return String(localized: "nutrition.unit.grams")
        case .portion(let portion):
            let label = portion.label == "portion" ? String(localized: "nutrition.unit.serving") : portion.label
            return "\(label) (\(Format.grams(portion.grams)))"
        }
    }

    /// Les textes montrés pour une écriture refusée par le serveur.
    static var writeLabels: NutritionWrites.Labels {
        NutritionWrites.Labels(
            createMeal: { String(localized: "nutrition.write.createMeal \(slotName($0))") },
            createFood: { String(localized: "nutrition.write.createFood \($0)") },
            addItem: { String(localized: "nutrition.write.addItem \($0)") },
            removeItem: { String(localized: "nutrition.write.deleteItem \($0)") }
        )
    }

    static var editLabels: MealEditModel.Labels {
        MealEditModel.Labels(
            updateItem: { String(localized: "nutrition.write.updateItem \($0)") },
            deleteItem: { String(localized: "nutrition.write.deleteItem \($0)") },
            moveMeal: { String(localized: "nutrition.write.moveMeal \(slotName($0))") },
            deleteMeal: { String(localized: "nutrition.write.deleteMeal") }
        )
    }

    /// La recette vue comme un aliment (valeurs pour 100 g calculées par le serveur), pour choisir la dose.
    static func food(from recipe: Recipe) -> Food {
        Food(id: recipe.id, name: recipe.name, kcalPer100g: recipe.kcalPer100g, proteinPer100g: recipe.proteinPer100g,
             carbsPer100g: recipe.carbsPer100g, fatPer100g: recipe.fatPer100g, portions: recipe.portions,
             source: FoodSource.recipe.rawValue)
    }
}

/// Un aliment à présenter dans une feuille (`sheet(item:)` demande `Identifiable`).
struct FoodSelection: Identifiable {
    let food: Food
    let lastGrams: Double?
    /// Recette : l'élément part avec l'identifiant de la recette.
    let recipe: Recipe?
    var id: String { recipe.map { "recipe:\($0.id.rawValue)" } ?? food.stableKey }

    init(food: Food, lastGrams: Double? = nil) {
        self.food = food
        self.lastGrams = lastGrams
        recipe = nil
    }

    init(recipe: Recipe) {
        food = NutritionText.food(from: recipe)
        lastGrams = nil
        self.recipe = recipe
    }
}

/// Un champ numérique tolérant (virgule ou point) qui accepte le vide.
struct NumberField: View {
    let titleKey: LocalizedStringKey
    @Binding var value: Double?
    var unit: String?
    @State private var text = ""
    @FocusState private var focused: Bool

    var body: some View {
        LabeledContent {
            HStack(spacing: 4) {
                TextField(titleKey, text: $text)
                    .keyboardType(.decimalPad)
                    .multilineTextAlignment(.trailing)
                    .focused($focused)
                    .accessibilityLabel(Text(titleKey))
                if let unit {
                    Text(verbatim: unit)
                        .foregroundStyle(.secondary)
                        .accessibilityHidden(true)
                }
            }
        } label: {
            Text(titleKey)
        }
        .frame(minHeight: 44)
        .onAppear { text = Self.format(value) }
        .onChange(of: text) { _, newText in
            value = Self.parse(newText)
        }
        .onChange(of: value) { _, newValue in
            if !focused { text = Self.format(newValue) }
        }
    }

    static func parse(_ text: String) -> Double? {
        let cleaned = text.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ",", with: ".")
        guard !cleaned.isEmpty else { return nil }
        return Double(cleaned)
    }

    static func format(_ value: Double?) -> String {
        guard let value else { return "" }
        return value.formatted(.number.precision(.fractionLength(0...2)).grouping(.never))
    }
}

/// Une ligne d'aliment dans une liste : nom, marque, kcal pour 100 g.
struct FoodRow: View {
    let food: Food
    var detail: String?

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: food.name)
                    .font(.body)
                    .foregroundStyle(Color("Ink"))
                if let subtitle {
                    Text(verbatim: subtitle)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 8)
            if let kcal = food.kcalPer100g {
                Text("nutrition.per100g \(Format.whole(kcal))")
                    .font(.footnote.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.trailing)
            }
        }
        .frame(minHeight: 44)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    private var subtitle: String? {
        let parts = [food.brand, detail].compactMap { $0 }.filter { !$0.isEmpty }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }
}
