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

/// La dose, en grammes ou en portions : − et +, saisie au clavier, ou une dose courante en un geste.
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
                stepButton(symbol: "minus", label: "nutrition.detail.less") { choice.decrement() }
                NumberField(titleKey: "nutrition.detail.amount", value: $quantity,
                            unit: choice.unit == .grams ? String(localized: "nutrition.unit.g") : nil)
                    .font(.title3.weight(.bold).monospacedDigit())
                    .padding(.horizontal, FadioSpacing.s)
                    .background(Color.fadioSurface2, in: RoundedRectangle(cornerRadius: FadioRadius.control, style: .continuous))
                stepButton(symbol: "plus", label: "nutrition.detail.more") { choice.increment() }
            }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: typeSize.isAccessibilitySize ? 120 : 64), spacing: FadioSpacing.xs)],
                      spacing: FadioSpacing.xs) {
                ForEach(choice.quickAmounts, id: \.self) { amount in
                    quickButton(amount)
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
            Text(verbatim: choice.unit == .grams ? Format.grams(amount) : "× " + amount.formatted(.number.precision(.fractionLength(0...1))))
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

    private func stepButton(symbol: String, label: LocalizedStringKey, change: @escaping () -> Void) -> some View {
        Button {
            change()
            quantity = choice.quantity
            Haptics.selection()
        } label: {
            Image(systemName: symbol)
        }
        .buttonStyle(.fadioIcon)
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

/// Fibres, sucres, graisses saturées, sel : seulement ce qui est connu.
struct MicrosCard: View {
    let values: NutritionValues

    var body: some View {
        let known = MicroNutrient.allCases.filter { $0.grams(in: values) != nil }
        if !known.isEmpty {
            FadioCard(spacing: FadioSpacing.xs) {
                Text("nutrition.facts.micros")
                    .font(.headline)
                    .foregroundStyle(.fadioInk)
                    .accessibilityAddTraits(.isHeader)
                ForEach(known, id: \.self) { nutrient in
                    FactRow(name: Text(nutrient.name), value: NutritionText.preciseGrams(nutrient.grams(in: values) ?? 0))
                }
            }
        }
    }
}

/// Les valeurs pour 100 g, telles que sur l'étiquette.
struct Per100Card: View {
    let food: Food

    var body: some View {
        if let kcal = food.kcalPer100g {
            let values = food.nutrition(forGrams: 100)
            FadioCard(spacing: FadioSpacing.xs) {
                Text("nutrition.facts.per100")
                    .font(.headline)
                    .foregroundStyle(.fadioInk)
                    .accessibilityAddTraits(.isHeader)
                FactRow(name: Text("nutrition.detail.energy"), value: NutritionText.kcal(kcal))
                ForEach(MacroKey.allCases, id: \.self) { macro in
                    FactRow(name: Text(macro.name), value: NutritionText.preciseGrams(macro.grams(in: values)))
                }
                ForEach(MicroNutrient.allCases.filter { $0.grams(in: values) != nil }, id: \.self) { nutrient in
                    FactRow(name: Text(nutrient.name), value: NutritionText.preciseGrams(nutrient.grams(in: values) ?? 0))
                }
            }
        }
    }
}

private struct FactRow: View {
    let name: Text
    let value: String

    var body: some View {
        HStack {
            name
                .foregroundStyle(.fadioInk2)
            Spacer()
            Text(verbatim: value)
                .monospacedDigit()
                .foregroundStyle(.fadioInk)
        }
        .font(.subheadline)
        .frame(minHeight: 32)
        .accessibilityElement(children: .combine)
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
