import SwiftUI
import FadioFeatures

/// La fiche d'un aliment : choisir la dose (grammes ou portions), voir l'aperçu, ajouter en un geste.
struct FoodDetailView: View {
    let selection: FoodSelection
    /// Le moment visé, affiché sur le bouton (« Ajouter au déjeuner »).
    let slotName: String
    let onAdd: (PortionChoice) async -> Bool

    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var choice: PortionChoice
    @State private var quantity: Double?
    @State private var isAdding = false
    @State private var addedCount = 0

    init(selection: FoodSelection, slotName: String, onAdd: @escaping (PortionChoice) async -> Bool) {
        self.selection = selection
        self.slotName = slotName
        self.onAdd = onAdd
        let initial = PortionChoice.initial(for: selection.food, lastGrams: selection.lastGrams)
        _choice = State(initialValue: initial)
        _quantity = State(initialValue: initial.quantity)
    }

    private var food: Food { selection.food }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: FadioSpacing.m) {
                    header
                    ratingCard
                    quantityCard
                    previewCard
                }
                .padding(FadioSpacing.m)
            }
            .scrollDismissesKeyboard(.interactively)
            .background(Color.fadioBackground.ignoresSafeArea())
            .navigationTitle(Text(verbatim: food.name))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("action.cancel") { dismiss() }
                }
            }
            .safeAreaInset(edge: .bottom) {
                Button {
                    Task { await add() }
                } label: {
                    Group {
                        if isAdding {
                            ProgressView()
                        } else {
                            Text("nutrition.detail.add \(slotName)")
                        }
                    }
                    .frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(.fadioPrimary)
                .disabled(!choice.isValid || isAdding)
                .padding(.horizontal, FadioSpacing.m)
                .padding(.vertical, FadioSpacing.s)
                .background(.bar)
            }
            .onChange(of: quantity) { _, newValue in
                choice.quantity = newValue ?? 0
            }
            .sensoryFeedback(.success, trigger: addedCount)
        }
        .presentationDetents([.medium, .large])
    }

    // MARK: Parties

    /// Nom, marque et valeurs pour 100 g (kcal et macros P/G/L).
    private var header: some View {
        VStack(alignment: .leading, spacing: FadioSpacing.xxs) {
            Text(verbatim: food.name)
                .font(.title2.weight(.heavy))
                .foregroundStyle(.fadioInk)
                .accessibilityAddTraits(.isHeader)
            if let brand = food.brand, !brand.isEmpty {
                Text(verbatim: brand)
                    .font(.subheadline)
                    .foregroundStyle(.fadioInk2)
            }
            if let kcal = food.kcalPer100g {
                HStack(spacing: FadioSpacing.xs) {
                    Text("nutrition.per100g \(Format.whole(kcal))")
                        .font(.footnote.weight(.semibold).monospacedDigit())
                        .foregroundStyle(.fadioInk2)
                    ItemMacrosLine(values: per100g)
                }
                .padding(.top, 2)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    private var per100g: NutritionValues { food.per100gValues }

    /// Le Nutri-Score estimé et les alertes douces (pour 100 g), seulement si les valeurs le permettent.
    @ViewBuilder
    private var ratingCard: some View {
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

    private var quantityCard: some View {
        FadioCard {
            Text("nutrition.detail.quantity")
                .font(.headline)
                .foregroundStyle(.fadioInk)
                .accessibilityAddTraits(.isHeader)
            let units = PortionChoice.units(for: food)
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
            // Aux tailles d'accessibilité, les boutons passent au-dessus et au-dessous du champ.
            let stepperLayout = typeSize.isAccessibilitySize
                ? AnyLayout(VStackLayout(spacing: FadioSpacing.s)) : AnyLayout(HStackLayout(spacing: FadioSpacing.s))
            stepperLayout {
                Button {
                    choice.decrement()
                    quantity = choice.quantity
                    Haptics.selection()
                } label: {
                    Image(systemName: "minus")
                }
                .buttonStyle(.fadioIcon)
                .accessibilityLabel(Text("nutrition.detail.less"))

                NumberField(titleKey: "nutrition.detail.amount", value: $quantity,
                            unit: choice.unit == .grams ? String(localized: "nutrition.unit.g") : nil)
                    .font(.title3.weight(.bold).monospacedDigit())
                    .padding(.horizontal, FadioSpacing.s)
                    .background(Color.fadioSurface2, in: RoundedRectangle(cornerRadius: FadioRadius.control, style: .continuous))

                Button {
                    choice.increment()
                    quantity = choice.quantity
                    Haptics.selection()
                } label: {
                    Image(systemName: "plus")
                }
                .buttonStyle(.fadioIcon)
                .accessibilityLabel(Text("nutrition.detail.more"))
            }
            if case .portion = choice.unit, choice.isValid {
                Text("nutrition.detail.equals \(Format.grams(choice.grams))")
                    .font(.footnote.monospacedDigit())
                    .foregroundStyle(.fadioInk2)
            }
        }
    }

    private var previewCard: some View {
        let preview = choice.preview(of: food)
        return VStack(alignment: .leading, spacing: FadioSpacing.xs) {
            FadioCard {
                Text("nutrition.detail.preview")
                    .font(.headline)
                    .foregroundStyle(.fadioInk)
                    .accessibilityAddTraits(.isHeader)
                if let kcal = preview.kcal, choice.isValid {
                    Text(verbatim: NutritionText.kcal(kcal))
                        .font(.largeTitle.weight(.heavy).monospacedDigit())
                        .foregroundStyle(.fadioInk)
                        .accessibilityLabel(Text("nutrition.detail.energy"))
                        .accessibilityValue(Text(verbatim: NutritionText.kcal(kcal)))
                    FadioMacroStack(protein: MacroKey.protein.grams(in: preview), carbs: MacroKey.carbs.grams(in: preview),
                                    fat: MacroKey.fat.grams(in: preview), height: 8)
                    macroTiles(preview)
                } else if food.kcalPer100g == nil {
                    Text("nutrition.detail.noValues")
                        .font(.subheadline)
                        .foregroundStyle(.fadioInk2)
                }
            }
            Text("nutrition.detail.preview.footer")
                .font(.footnote)
                .foregroundStyle(.fadioInk2)
                .padding(.horizontal, FadioSpacing.xxs)
        }
    }

    private func macroTiles(_ values: NutritionValues) -> some View {
        let columns = typeSize.isAccessibilitySize
            ? [GridItem(.flexible())]
            : Array(repeating: GridItem(.flexible(), spacing: FadioSpacing.xs), count: 3)
        return LazyVGrid(columns: columns, spacing: FadioSpacing.xs) {
            ForEach(MacroKey.allCases, id: \.self) { macro in
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 4) {
                        MacroDot(macro: macro)
                        Text(macro.name)
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.fadioInk2)
                    }
                    Text(verbatim: NutritionText.preciseGrams(macro.grams(in: values)))
                        .font(.headline.weight(.heavy).monospacedDigit())
                        .foregroundStyle(macro.kind.text)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(FadioSpacing.xs)
                .background(macro.kind.fill.opacity(0.10), in: RoundedRectangle(cornerRadius: FadioRadius.control, style: .continuous))
                .accessibilityElement(children: .combine)
            }
        }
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

    private func add() async {
        isAdding = true
        defer { isAdding = false }
        if await onAdd(choice) {
            addedCount += 1
            dismiss()
        }
    }
}

/// La bande Nutri-Score : les cinq lettres, celle de l'aliment mise en avant, et le mot « estimé ».
struct NutriScoreStrip: View {
    let grade: NutriScoreGrade

    var body: some View {
        HStack(spacing: FadioSpacing.s) {
            Text("nutrition.nutriscore.title")
                .font(.subheadline.weight(.semibold))
            Spacer(minLength: 4)
            HStack(spacing: 2) {
                ForEach(NutriScoreGrade.allCases, id: \.self) { candidate in
                    let selected = candidate == grade
                    Text(verbatim: candidate.letter)
                        .font((selected ? Font.headline : Font.caption).weight(.heavy))
                        .foregroundStyle(selected ? Color.white : Self.color(candidate))
                        .frame(width: selected ? 32 : 22, height: selected ? 32 : 22)
                        .background(Self.color(candidate).opacity(selected ? 1 : 0.2),
                                    in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                }
            }
        }
        .frame(minHeight: 44)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("nutrition.nutriscore.title"))
        .accessibilityValue(Text("nutrition.nutriscore.a11y \(grade.letter)"))
    }

    static func color(_ grade: NutriScoreGrade) -> Color {
        switch grade {
        case .a, .b: return .fadioSuccess
        case .c: return .fadioAmber
        case .d, .e: return .fadioCoral
        }
    }
}

extension Food {
    /// Les valeurs pour 100 g (kcal et macros), pour la ligne « P/G/L » d'un aliment.
    var per100gValues: NutritionValues {
        NutritionValues(kcal: kcalPer100g, protein: proteinPer100g, carbs: carbsPer100g, fat: fatPer100g)
    }
}

extension FoodAlert {
    var title: LocalizedStringKey {
        switch self {
        case .sugar: return "nutrition.alert.sugar"
        case .saturatedFat: return "nutrition.alert.saturatedFat"
        case .salt: return "nutrition.alert.salt"
        }
    }
}
