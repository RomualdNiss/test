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
        case "snack", "afternoon_snack", "collation": return String(localized: "nutrition.slot.snack")
        // Un repas sans moment connu : « Repas », jamais la clé du serveur.
        case "", "meal": return String(localized: "nutrition.log.slot")
        default: return key.replacingOccurrences(of: "_", with: " ").capitalized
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
            return "\(portionName(portion)) (\(Format.grams(portion.grams)))"
        }
    }

    /// « portion » (nom générique, traduit) ou le nom donné par la fiche (« pot »).
    static func portionName(_ portion: Portion) -> String {
        portion.label == "portion" || portion.label.isEmpty ? String(localized: "nutrition.unit.serving") : portion.label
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
    /// La valeur peut aussi changer d'ailleurs (− et +) pendant que le clavier est ouvert : le champ la suit.
    var followsWhileFocused = false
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
            // Ce que l'on est en train de taper (« 1, ») n'est jamais réécrit.
            if !focused || (followsWhileFocused && Self.parse(text) != newValue) { text = Self.format(newValue) }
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

// MARK: - Refonte : couleurs, noms et formats partagés

extension MacroKey {
    /// La couleur de la macro (protéines corail, glucides bleu, lipides violet ; jamais ambre).
    var kind: MacroKind {
        switch self {
        case .protein: return .protein
        case .carbs: return .carbs
        case .fat: return .fat
        }
    }

    var name: LocalizedStringKey {
        switch self {
        case .protein: return "nutrition.macro.name.protein"
        case .carbs: return "nutrition.macro.name.carbs"
        case .fat: return "nutrition.macro.name.fat"
        }
    }

    /// L'initiale montrée à côté des grammes d'un aliment (« 8 P »).
    var initial: String {
        switch self {
        case .protein: return String(localized: "nutrition.macro.initial.protein")
        case .carbs: return String(localized: "nutrition.macro.initial.carbs")
        case .fat: return String(localized: "nutrition.macro.initial.fat")
        }
    }

    var spokenName: String {
        switch self {
        case .protein: return String(localized: "nutrition.macro.name.protein")
        case .carbs: return String(localized: "nutrition.macro.name.carbs")
        case .fat: return String(localized: "nutrition.macro.name.fat")
        }
    }
}

extension MicroNutrient {
    var name: LocalizedStringKey {
        switch self {
        case .fiber: return "nutrition.micro.fiber"
        case .sugar: return "nutrition.micro.sugar"
        case .saturatedFat: return "nutrition.micro.saturatedFat"
        case .salt: return "nutrition.micro.salt"
        }
    }

    var spokenName: String {
        switch self {
        case .fiber: return String(localized: "nutrition.micro.fiber")
        case .sugar: return String(localized: "nutrition.micro.sugar")
        case .saturatedFat: return String(localized: "nutrition.micro.saturatedFat")
        case .salt: return String(localized: "nutrition.micro.salt")
        }
    }
}

extension QuickDrink {
    var name: String {
        switch self {
        case .coffee: return String(localized: "nutrition.drink.coffee")
        case .tea: return String(localized: "nutrition.drink.tea")
        case .orangeJuice: return String(localized: "nutrition.drink.orangeJuice")
        case .beer: return String(localized: "nutrition.drink.beer")
        case .redWine: return String(localized: "nutrition.drink.redWine")
        case .zeroSoda: return String(localized: "nutrition.drink.zeroSoda")
        }
    }

    var symbolName: String {
        switch self {
        case .coffee: return "cup.and.saucer.fill"
        case .tea: return "mug.fill"
        case .orangeJuice: return "takeoutbag.and.cup.and.straw.fill"
        case .beer: return "wineglass"
        case .redWine: return "wineglass.fill"
        case .zeroSoda: return "bubbles.and.sparkles.fill"
        }
    }
}

extension NutritionText {
    /// Des grammes avec une décimale au plus (« 4,1 g »), pour le sel et les petites valeurs.
    static func preciseGrams(_ value: Double) -> String {
        Measurement(value: value, unit: UnitMass.grams)
            .formatted(.measurement(width: .abbreviated, usage: .asProvided,
                                    numberFormatStyle: .number.precision(.fractionLength(0...1))))
    }

    /// Les grammes d'une macro, arrondis (« 24 »).
    static func wholeGrams(_ value: Double) -> String { Format.whole(value) }

    /// « 8 P · 36 G · 4 L » pour VoiceOver : « protéines 8 g, glucides 36 g, lipides 4 g ».
    static func spokenMacros(_ values: NutritionValues) -> String {
        MacroKey.allCases.map { macro in
            String(localized: "nutrition.a11y.macro \(macro.spokenName) \(Format.grams(macro.grams(in: values)))")
        }.joined(separator: ", ")
    }

    /// L'heure locale d'un repas (« 08:02 »), dans le fuseau du profil.
    static func time(of timestamp: String?, timeZone: TimeZone) -> String? {
        guard let timestamp, let clock = NutritionJournal.clock(of: timestamp, timeZone: timeZone) else { return nil }
        var components = DateComponents()
        components.hour = clock.hour
        components.minute = clock.minute
        guard let date = Calendar(identifier: .gregorian).date(from: components) else { return nil }
        return date.formatted(date: .omitted, time: .shortened)
    }

    /// Le nom d'un moment, en minuscules au milieu d'une phrase (« au dîner »).
    static func slotNameInSentence(_ key: String, slots: [MealSlot]) -> String {
        slotName(key, slots: slots).lowercased()
    }
}

/// La pastille d'une macro (petit rond coloré) devant sa valeur.
struct MacroDot: View {
    let macro: MacroKey
    var size: CGFloat = 8

    var body: some View {
        Circle()
            .fill(macro.kind.fill)
            .frame(width: size, height: size)
            .accessibilityHidden(true)
    }
}

/// « 8 P · 36 G · 4 L » en couleurs (texte coloré lisible).
struct ItemMacrosLine: View {
    let values: NutritionValues

    var body: some View {
        HStack(spacing: 6) {
            ForEach(MacroKey.allCases, id: \.self) { macro in
                Text(verbatim: "\(NutritionText.wholeGrams(macro.grams(in: values))) \(macro.initial)")
                    .foregroundStyle(macro.kind.text)
            }
        }
        .font(.caption.weight(.semibold).monospacedDigit())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: NutritionText.spokenMacros(values)))
    }
}

/// « Protéines   72/130 g » puis la barre dessous, pleine largeur : les trois barres ont la même longueur,
/// quelle que soit la valeur écrite.
struct MacroGoalBar: View {
    let macro: MacroKey
    let value: Double
    let goal: Double?

    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 2)) : AnyLayout(HStackLayout(spacing: 8))
        VStack(alignment: .leading, spacing: 4) {
            layout {
                Text(macro.name)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.fadioInk2)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Text(verbatim: valueText)
                    .font(.subheadline.weight(.bold).monospacedDigit())
                    .foregroundStyle(macro.kind.text)
                    .fixedSize()
            }
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            FadioProgressBar(progress: goal.map { $0 > 0 ? value / $0 : 0 } ?? 0, color: macro.kind.fill)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(macro.name))
        .accessibilityValue(Text(verbatim: valueText))
    }

    private var valueText: String {
        if let goal, goal > 0 {
            return String(localized: "nutrition.home.valueOfGoal \(NutritionText.wholeGrams(value)) \(Format.grams(goal))")
        }
        return Format.grams(value)
    }
}

/// Le bandeau de confirmation d'un geste (ajout, copie, favori), annoncé par VoiceOver.
struct NutritionToast: View {
    let message: String

    var body: some View {
        Label {
            Text(verbatim: message)
        } icon: {
            Image(systemName: "checkmark.circle.fill")
                .foregroundStyle(.fadioSuccess)
        }
        .font(.subheadline.weight(.semibold))
        .padding(.horizontal, FadioSpacing.m)
        .frame(minHeight: 44)
        .background(.regularMaterial, in: Capsule())
        .fadioShadow(1.6)
        .accessibilityAddTraits(.isStaticText)
    }
}

extension NutritionHomeModel.Feedback {
    var message: String {
        switch self {
        case let .added(name, kcal):
            if let kcal { return String(localized: "nutrition.feedback.addedKcal \(name) \(NutritionText.kcal(kcal))") }
            return String(localized: "nutrition.feedback.added \(name)")
        case let .copied(count, kcal):
            if let kcal { return String(localized: "nutrition.feedback.copiedKcal \(count) \(NutritionText.kcal(kcal))") }
            return String(localized: "nutrition.feedback.copied \(count)")
        case let .favoriteSaved(name): return String(localized: "nutrition.feedback.favoriteSaved \(name)")
        case let .favoriteDeleted(name): return String(localized: "nutrition.feedback.favoriteDeleted \(name)")
        case let .itemUpdated(name): return String(localized: "nutrition.feedback.itemUpdated \(name)")
        case let .itemDeleted(name): return String(localized: "nutrition.feedback.itemDeleted \(name)")
        case let .itemMoved(name): return String(localized: "nutrition.feedback.itemMoved \(name)")
        }
    }
}

extension NutritionText {
    static var homeLabels: NutritionHomeModel.Labels {
        NutritionHomeModel.Labels(
            writes: writeLabels,
            saveFavorite: { String(localized: "nutrition.write.saveFavorite \($0)") },
            deleteFavorite: { String(localized: "nutrition.write.deleteFavorite \($0)") },
            updateItem: { String(localized: "nutrition.write.updateItem \($0)") },
            deleteItem: { String(localized: "nutrition.write.deleteItem \($0)") }
        )
    }
}
