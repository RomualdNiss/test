import SwiftUI
import FadioFeatures

// Les blocs communs aux fiches d'aliment : avant l'ajout (`FoodDetailView`), depuis le journal
// (`MealItemDetailView`) et depuis un repas (`MealEditView`).

/// Le Nutri-Score estimé et les alertes douces (pour 100 g), seulement si les valeurs le permettent.
struct FoodRatingCard: View {
    let food: Food

    var body: some View {
        let grade = NutriScore.grade(of: food)
        let alerts = FoodAlert.alerts(for: food)
        if grade != nil || !alerts.isEmpty {
            VStack(alignment: .leading, spacing: FadioSpacing.xs) {
                FadioCard(spacing: FadioSpacing.xs) {
                    if let grade {
                        NutriScoreStrip(grade: grade)
                    }
                    ForEach(alerts, id: \.self) { alert in
                        Label {
                            Text(alert.title)
                                .foregroundStyle(.fadioInk)
                        } icon: {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .foregroundStyle(.fadioCoral)
                        }
                        .font(.subheadline)
                        .frame(minHeight: 32)
                    }
                }
                if grade != nil {
                    Text("nutrition.nutriscore.footer")
                        .font(.footnote)
                        .foregroundStyle(.fadioInk2)
                        .padding(.horizontal, FadioSpacing.xxs)
                }
            }
        }
    }
}

/// La dose, en grammes ou en portions : − et + (appui long pour aller vite), saisie au clavier, et en grammes
/// quelques doses courantes en un geste.
struct PortionQuantityCard: View {
    @Binding var choice: PortionChoice

    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var units: [PortionUnit]
    @State private var quantity: Double?

    init(choice: Binding<PortionChoice>, units: [PortionUnit]) {
        _choice = choice
        // Une ancienne portion que la fiche ne connaît plus reste proposée.
        _units = State(initialValue: units.contains(choice.wrappedValue.unit) ? units : units + [choice.wrappedValue.unit])
        _quantity = State(initialValue: choice.wrappedValue.quantity)
    }

    var body: some View {
        FadioCard {
            // L'unité sur la ligne du titre, tant que son nom y tient.
            ViewThatFits(in: .horizontal) {
                HStack(spacing: FadioSpacing.xs) {
                    title
                    Spacer(minLength: FadioSpacing.xs)
                    unitPicker.fixedSize()
                }
                VStack(alignment: .leading, spacing: FadioSpacing.xxs) {
                    title
                    unitPicker
                }
            }
            // Aux tailles d'accessibilité, les boutons passent au-dessus et au-dessous du champ.
            let layout = typeSize.isAccessibilitySize
                ? AnyLayout(VStackLayout(spacing: FadioSpacing.s)) : AnyLayout(HStackLayout(spacing: FadioSpacing.s))
            layout {
                stepButton(symbol: "minus", label: "nutrition.detail.less") { choice.decrement(times: $0) }
                NumberField(titleKey: "nutrition.detail.amount", value: $quantity,
                            unit: choice.unit == .grams ? String(localized: "nutrition.unit.g") : nil,
                            followsWhileFocused: true)
                    .font(.title3.weight(.bold).monospacedDigit())
                    .padding(.horizontal, FadioSpacing.s)
                    .background(Color.fadioSurface2, in: RoundedRectangle(cornerRadius: FadioRadius.control, style: .continuous))
                stepButton(symbol: "plus", label: "nutrition.detail.more") { choice.increment(times: $0) }
            }
            if !choice.quickAmounts.isEmpty {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: typeSize.isAccessibilitySize ? 120 : 64), spacing: FadioSpacing.xs)],
                          spacing: FadioSpacing.xs) {
                    ForEach(choice.quickAmounts, id: \.self) { amount in
                        quickButton(amount)
                    }
                }
            }
            if case .portion = choice.unit, choice.isValid {
                Text("nutrition.detail.equals \(Format.grams(choice.grams))")
                    .font(.footnote.monospacedDigit())
                    .foregroundStyle(.fadioInk2)
            }
        }
        .onChange(of: quantity) { _, newValue in
            choice.quantity = newValue ?? 0
        }
    }

    private var title: some View {
        Text("nutrition.detail.quantity")
            .font(.headline)
            .foregroundStyle(.fadioInk)
            .accessibilityAddTraits(.isHeader)
    }

    @ViewBuilder
    private var unitPicker: some View {
        if units.count > 1 {
            Picker("nutrition.detail.unit", selection: unitBinding) {
                ForEach(units, id: \.self) { unit in
                    Text(verbatim: NutritionText.unitName(unit)).tag(unit)
                }
            }
            .pickerStyle(.menu)
            .tint(Color.fadioVioletText)
            .frame(minHeight: 44)
        }
    }

    private func quickButton(_ amount: Double) -> some View {
        let selected = choice.quantity == amount
        return Button {
            quantity = amount
            choice.quantity = amount
            Haptics.selection()
        } label: {
            Text(verbatim: Format.grams(amount))
                .font(.subheadline.weight(.bold).monospacedDigit())
                .foregroundStyle(selected ? Color.white : Color.fadioInk)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .frame(maxWidth: .infinity, minHeight: 44)
                .background(selected ? Color.fadioViolet : Color.fadioSurface2, in: Capsule())
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("nutrition.quick.\(Int(amount * 10))")
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func stepButton(symbol: String, label: LocalizedStringKey, change: @escaping (Int) -> Void) -> some View {
        // En portions, on accélère sans sauter de crans : 0,5 par 0,5.
        HoldStepButton(maxMultiplier: choice.unit == .grams ? 5 : 1) { times in
            change(times)
            quantity = choice.quantity
        } label: {
            Image(systemName: symbol)
                .font(.system(size: 18, weight: .bold))
                .foregroundStyle(.fadioInk)
                .frame(width: 44, height: 44)
                .background(Color("Surface"), in: Circle())
                .fadioShadow(0.8)
                .contentShape(Circle())
        }
        .accessibilityLabel(Text(label))
    }

    private var unitBinding: Binding<PortionUnit> {
        Binding(
            get: { choice.unit },
            set: { newUnit in
                choice.switchUnit(to: newUnit)
                quantity = choice.quantity
            }
        )
    }
}

/// Les valeurs pour 100 g, rangées comme sur l'étiquette : « dont sucres » sous glucides, « dont saturés » sous
/// lipides. Si elles ne correspondent pas au paquet, on les corrige d'ici.
struct Per100Card: View {
    let food: Food
    /// Absent : la fiche ne se modifie pas.
    var edit: (() -> Void)?

    var body: some View {
        let known = FoodNutrient.allCases.filter { $0 == .kcal || $0.per100(in: food) != nil }
        if food.kcalPer100g != nil || edit != nil {
            FadioCard(spacing: FadioSpacing.xs) {
                Text("nutrition.facts.per100")
                    .font(.headline)
                    .foregroundStyle(.fadioInk)
                    .accessibilityAddTraits(.isHeader)
                if let kcal = food.kcalPer100g {
                    VStack(spacing: 0) {
                        ForEach(known, id: \.self) { nutrient in
                            FactRow(name: Text(nutrient.name),
                                    value: nutrient == .kcal ? NutritionText.kcal(kcal)
                                        : NutritionText.preciseGrams(nutrient.per100(in: food) ?? 0),
                                    isDetail: nutrient.isDetail)
                        }
                    }
                } else {
                    Text("nutrition.detail.noValues")
                        .font(.subheadline)
                        .foregroundStyle(.fadioInk2)
                }
                if let edit {
                    Button(action: edit) {
                        Label(food.sourceValue == .recipe ? LocalizedStringKey("nutrition.facts.editRecipe")
                                  : LocalizedStringKey("nutrition.facts.edit"), systemImage: "pencil")
                    }
                    .buttonStyle(.fadioSecondaryWide)
                    .accessibilityIdentifier("nutrition.facts.edit")
                }
            }
        }
    }
}

private struct FactRow: View {
    let name: Text
    let value: String
    let isDetail: Bool

    var body: some View {
        HStack {
            name
                .fontWeight(isDetail ? .regular : .semibold)
                .foregroundStyle(isDetail ? Color.fadioInk2 : Color.fadioInk)
                .padding(.leading, isDetail ? FadioSpacing.m : 0)
            Spacer()
            Text(verbatim: value)
                .fontWeight(isDetail ? .regular : .semibold)
                .monospacedDigit()
                .foregroundStyle(isDetail ? Color.fadioInk2 : Color.fadioInk)
        }
        .font(.subheadline)
        .frame(minHeight: isDetail ? 26 : 32)
        .accessibilityElement(children: .combine)
    }
}

extension FoodNutrient {
    var name: LocalizedStringKey {
        switch self {
        case .kcal: return "nutrition.detail.energy"
        case .protein: return "nutrition.macro.name.protein"
        case .carbs: return "nutrition.macro.name.carbs"
        case .sugar: return "nutrition.food.sugar"
        case .fat: return "nutrition.macro.name.fat"
        case .saturatedFat: return "nutrition.food.saturatedFat"
        case .fiber: return "nutrition.micro.fiber"
        case .salt: return "nutrition.micro.salt"
        }
    }
}

/// Les trois macros d'une dose, avec la part de l'objectif du jour quand il est connu.
struct MacroTiles: View {
    let values: NutritionValues
    var goals: DayEnergy?

    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let columns = typeSize.isAccessibilitySize
            ? [GridItem(.flexible())]
            : Array(repeating: GridItem(.flexible(), spacing: FadioSpacing.xs), count: 3)
        LazyVGrid(columns: columns, spacing: FadioSpacing.xs) {
            ForEach(MacroKey.allCases, id: \.self) { macro in
                tile(macro)
            }
        }
    }

    private func tile(_ macro: MacroKey) -> some View {
        let value = macro.grams(in: values)
        return VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 4) {
                MacroDot(macro: macro)
                Text(macro.name)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.fadioInk2)
            }
            Text(verbatim: NutritionText.preciseGrams(value))
                .font(.title3.weight(.heavy).monospacedDigit())
                .foregroundStyle(macro.kind.text)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            if let share = NutritionJournal.dayShare(value, goal: goal(for: macro)) {
                Text("nutrition.item.dayShare \(Format.whole(share * 100))")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.fadioInk2)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(FadioSpacing.s)
        .background(Color.fadioSurface, in: RoundedRectangle(cornerRadius: FadioRadius.control, style: .continuous))
        .accessibilityElement(children: .combine)
    }

    private func goal(for macro: MacroKey) -> Double? {
        switch macro {
        case .protein: return goals?.proteinGoal
        case .carbs: return goals?.carbsGoal
        case .fat: return goals?.fatGoal
        }
    }
}
