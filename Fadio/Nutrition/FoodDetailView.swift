import SwiftUI
import FadioFeatures

/// La fiche d'un aliment : ses valeurs pour la dose choisie, la dose (grammes ou portions), puis l'ajout.
/// Ouverte en grand : à mi-hauteur, seul « Ajouter » se voyait et la quantité passait inaperçue.
/// Les valeurs et la quantité tiennent sans défiler jusqu'au plus petit iPhone (vérifié par `testYScannedFood`).
struct FoodDetailView: View {
    let selection: FoodSelection
    /// Le moment visé, affiché sur le bouton (« Ajouter au déjeuner »).
    let slotName: String
    /// L'aliment ajouté : celui de la sélection, ou sa version corrigée ici.
    let onAdd: (Food, PortionChoice) async -> Bool

    @Environment(AppModel.self) private var app
    @Environment(\.fadioContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var choice: PortionChoice
    @State private var isAdding = false
    @State private var addedCount = 0
    @State private var food: Food
    @State private var isEditing = false
    /// Change quand la fiche est corrigée : les portions proposées sont relues.
    @State private var revision = 0

    init(selection: FoodSelection, slotName: String, onAdd: @escaping (Food, PortionChoice) async -> Bool) {
        self.selection = selection
        self.slotName = slotName
        self.onAdd = onAdd
        _choice = State(initialValue: PortionChoice.initial(for: selection.food, lastGrams: selection.lastGrams))
        _food = State(initialValue: selection.food)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: FadioSpacing.m) {
                    header
                    previewCard
                    PortionQuantityCard(choice: $choice, units: PortionChoice.units(for: food))
                        .id(revision)
                    Text("nutrition.detail.preview.footer")
                        .font(.footnote)
                        .foregroundStyle(.fadioInk2)
                        .padding(.horizontal, FadioSpacing.xxs)
                    FoodRatingCard(food: food)
                    Per100Card(food: food) { isEditing = true }
                }
                .padding(FadioSpacing.m)
            }
            .scrollDismissesKeyboard(.interactively)
            .keyboardDoneButton()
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
                .accessibilityIdentifier("nutrition.detail.add")
                .disabled(!choice.isValid || isAdding)
                .padding(.horizontal, FadioSpacing.m)
                .padding(.vertical, FadioSpacing.s)
                .background(.bar)
            }
            .sensoryFeedback(.success, trigger: addedCount)
            .sheet(isPresented: $isEditing) {
                FoodEditorView(food: food, barcode: nil) { saved in
                    food = saved
                    // La portion choisie a pu disparaître avec la correction.
                    if !PortionChoice.units(for: saved).contains(choice.unit) { choice = PortionChoice.initial(for: saved, lastGrams: choice.grams) }
                    revision += 1
                }
            }
            .task(id: app.syncGeneration) {
                // Une recette modifiée d'ici : ses valeurs sont recalculées par le serveur, on les relit.
                guard app.syncGeneration > 0, food.sourceValue == .recipe, let id = food.id else { return }
                let fresh: Fresh<LenientObject<Food>>? = try? await context.reader.fetch(Endpoints.food(id: id))
                if let recipe = fresh?.value.value { food = recipe }
            }
        }
        .presentationDetents([.large])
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

    private var previewCard: some View {
        let preview = choice.preview(of: food)
        return FadioCard {
            if let kcal = preview.kcal, choice.isValid {
                let layout = typeSize.isAccessibilitySize
                    ? AnyLayout(VStackLayout(alignment: .leading, spacing: FadioSpacing.xxs))
                    : AnyLayout(HStackLayout(alignment: .lastTextBaseline, spacing: FadioSpacing.xs))
                layout {
                    Text(verbatim: NutritionText.kcal(kcal))
                        .font(.largeTitle.weight(.heavy).monospacedDigit())
                        .foregroundStyle(.fadioInk)
                        .accessibilityLabel(Text("nutrition.detail.energy"))
                        .accessibilityValue(Text(verbatim: NutritionText.kcal(kcal)))
                    if !typeSize.isAccessibilitySize { Spacer(minLength: 0) }
                    previewTitle
                }
                FadioMacroStack(protein: MacroKey.protein.grams(in: preview), carbs: MacroKey.carbs.grams(in: preview),
                                fat: MacroKey.fat.grams(in: preview), height: 8)
                macroTiles(preview)
            } else {
                previewTitle
                if food.kcalPer100g == nil {
                    Text("nutrition.detail.noValues")
                        .font(.subheadline)
                        .foregroundStyle(.fadioInk2)
                }
            }
        }
    }

    private var previewTitle: some View {
        Text("nutrition.detail.preview")
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(.fadioInk2)
            .accessibilityAddTraits(.isHeader)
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

    private func add() async {
        isAdding = true
        defer { isAdding = false }
        if await onAdd(food, choice) {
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
