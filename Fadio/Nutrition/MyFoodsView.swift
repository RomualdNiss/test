import SwiftUI
import FadioFeatures

/// Mes aliments : ceux que j'ai créés ou copiés.
struct MyFoodsView: View {
    @Environment(\.fadioContext) private var context
    @State private var model: MyFoodsModel?

    var body: some View {
        NavigationStack {
            if let model {
                MyFoodsContent(model: model)
            } else {
                LoadingStateView()
            }
        }
        .task {
            guard model == nil else { return }
            let created = MyFoodsModel(context: context)
            model = created
            await created.load()
        }
    }
}

/// Un aliment à éditer (nil = nouveau).
private struct FoodEditing: Identifiable {
    let food: Food?
    let id = UUID()
}

private struct MyFoodsContent: View {
    @Bindable var model: MyFoodsModel

    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var editing: FoodEditing?

    var body: some View {
        content
            .navigationTitle("nutrition.myFoods.title")
            .searchable(text: $model.query, placement: .navigationBarDrawer(displayMode: .always),
                        prompt: Text("nutrition.myFoods.search"))
            .task(id: model.query) {
                try? await Task.sleep(for: .milliseconds(350))
                guard !Task.isCancelled else { return }
                await model.load()
            }
            .task(id: app.syncGeneration) {
                guard app.syncGeneration > 0 else { return }
                await model.load()
            }
            .refreshable { await model.load() }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("action.done") { dismiss() }
                }
                ToolbarItem(placement: .primaryAction) {
                    Button {
                        editing = FoodEditing(food: nil)
                    } label: {
                        Image(systemName: "plus")
                    }
                    .accessibilityLabel(Text("nutrition.myFoods.new"))
                }
            }
            .sheet(item: $editing) { item in
                FoodEditorView(food: item.food, barcode: nil)
            }
    }

    @ViewBuilder
    private var content: some View {
        switch model.foods {
        case .idle, .loading(nil):
            LoadingStateView()
        case .failed(let error, nil):
            ErrorStateView(message: error.userMessage) { await model.load() }
        default:
            let foods = model.foods.value ?? []
            if foods.isEmpty {
                ScrollView {
                    VStack(spacing: FadioSpacing.s) {
                        MascotView(pose: .apple, size: 96)
                        Text("nutrition.myFoods.empty.title")
                            .font(.title3.weight(.heavy))
                            .foregroundStyle(.fadioInk)
                            .multilineTextAlignment(.center)
                            .accessibilityAddTraits(.isHeader)
                        Text("nutrition.myFoods.empty.message")
                            .font(.subheadline)
                            .foregroundStyle(.fadioInk2)
                            .multilineTextAlignment(.center)
                        Button {
                            editing = FoodEditing(food: nil)
                        } label: {
                            Label("nutrition.myFoods.new", systemImage: "plus")
                        }
                        .buttonStyle(.fadioPrimary)
                        .padding(.top, FadioSpacing.xs)
                    }
                    .padding(FadioSpacing.xl)
                    .frame(maxWidth: 480)
                    .frame(maxWidth: .infinity)
                }
                .background(Color.fadioBackground.ignoresSafeArea())
            } else {
                List(foods, id: \.stableKey) { food in
                    Button {
                        editing = FoodEditing(food: food)
                    } label: {
                        VStack(alignment: .leading, spacing: 0) {
                            FoodRow(food: food)
                            if food.kcalPer100g != nil {
                                ItemMacrosLine(values: food.per100gValues)
                                    .padding(.bottom, FadioSpacing.xxs)
                            }
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .listRowBackground(Color.fadioSurface)
                }
                .fadioGroupedBackground()
            }
        }
    }
}

/// Créer ou modifier un aliment perso (pour 100 g ou par portion). Une recette ouvre son propre éditeur :
/// ses valeurs viennent de ses ingrédients.
struct FoodEditorView: View {
    let food: Food?
    let barcode: String?
    /// Appelé avec l'aliment enregistré (pour l'ajouter aussitôt à un repas).
    var onSaved: ((Food) -> Void)?

    @Environment(\.fadioContext) private var context
    @State private var model: FoodEditorModel?
    @State private var recipeID: FlexibleID?

    var body: some View {
        if let recipeID {
            RecipeEditorView(recipe: nil, recipeID: recipeID)
        } else {
            NavigationStack {
                if let model {
                    FoodEditorContent(model: model, onSaved: onSaved)
                } else {
                    LoadingStateView()
                }
            }
            .task { await prepare() }
        }
    }

    /// On relit la fiche : une ligne du journal ne dit pas toujours à qui est l'aliment, ni toutes ses valeurs.
    private func prepare() async {
        guard model == nil, recipeID == nil else { return }
        if food?.sourceValue == .recipe, let id = food?.id {
            recipeID = id
            return
        }
        var current = food
        if let id = food?.id, food?.userId == nil {
            let fresh: Fresh<LenientObject<Food>>? = try? await context.reader.fetch(Endpoints.food(id: id))
            if let found = fresh?.value.value { current = found }
            if current?.sourceValue == .recipe {
                recipeID = id
                return
            }
        }
        model = FoodEditorModel(context: context, food: current, barcode: barcode)
    }
}

private struct FoodEditorContent: View {
    @Bindable var model: FoodEditorModel
    let onSaved: ((Food) -> Void)?

    @Environment(\.dismiss) private var dismiss
    @State private var isSaving = false

    var body: some View {
        Form {
            Section {
                TextField("nutrition.food.name", text: $model.name)
                    .frame(minHeight: 44)
                TextField("nutrition.food.brand", text: $model.brand)
                    .frame(minHeight: 44)
                TextField("nutrition.food.barcode", text: $model.barcode)
                    .keyboardType(.numberPad)
                    .frame(minHeight: 44)
            }
            .listRowBackground(Color.fadioSurface)
            Section {
                NumberField(titleKey: "nutrition.food.serving", value: $model.servingSizeG, unit: String(localized: "nutrition.unit.g"))
                Picker("nutrition.food.basis", selection: basisBinding) {
                    Text("nutrition.food.per100g").tag(FoodEditorModel.Basis.per100)
                    Text("nutrition.food.perPortion").tag(FoodEditorModel.Basis.portion)
                }
                .pickerStyle(.segmented)
                .disabled(!model.canUsePortion)
                ForEach(FoodNutrient.allCases, id: \.self) { nutrient in
                    NumberField(titleKey: nutrient.name, value: valueBinding(nutrient),
                                unit: String(localized: nutrient == .kcal ? "nutrition.unit.kcal" : "nutrition.unit.g"))
                        .padding(.leading, nutrient.isDetail ? FadioSpacing.m : 0)
                }
                // Changer de base remplace le contenu des champs, même celui en cours de saisie.
                .id(model.basis)
            } header: {
                Text("nutrition.food.values")
            } footer: {
                VStack(alignment: .leading, spacing: FadioSpacing.xxs) {
                    if let kcal = model.kcalPer100g, let portion = model.kcalPerPortion {
                        Text("nutrition.food.preview \(NutritionText.kcal(kcal)) \(NutritionText.kcal(portion))")
                            .monospacedDigit()
                    } else if !model.canUsePortion {
                        Text("nutrition.food.basis.hint")
                    }
                    if model.forkedFrom != nil {
                        Text("nutrition.food.fork")
                    }
                }
            }
            .listRowBackground(Color.fadioSurface)
            Section {
                ForEach(model.portions.indices, id: \.self) { index in
                    HStack {
                        TextField("nutrition.food.portion.label", text: portionLabel(index))
                        NumberField(titleKey: "nutrition.food.portion.grams", value: portionGrams(index),
                                    unit: String(localized: "nutrition.unit.g"))
                            .frame(maxWidth: 140)
                    }
                }
                .onDelete { offsets in model.portions.remove(atOffsets: offsets) }
                if model.portions.count < FoodDraft.maxPortions {
                    Button {
                        model.addPortion()
                    } label: {
                        Label("nutrition.food.portion.add", systemImage: "plus")
                            .frame(minHeight: 44)
                    }
                }
            } header: {
                Text("nutrition.food.portions")
            }
            .listRowBackground(Color.fadioSurface)
            if !model.problems.isEmpty {
                Section {
                    ForEach(model.problems, id: \.self) { problem in
                        Label {
                            Text(problemText(problem))
                        } icon: {
                            Image(systemName: "exclamationmark.circle")
                        }
                        .foregroundStyle(.fadioCoralText)
                        .font(.footnote.weight(.semibold))
                    }
                }
                .listRowBackground(Color.fadioSurface)
            }
        }
        .fadioGroupedBackground()
        .scrollDismissesKeyboard(.interactively)
        .navigationTitle(model.isNew ? LocalizedStringKey("nutrition.food.new") : LocalizedStringKey("nutrition.food.edit"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("action.cancel") { dismiss() }
            }
            ToolbarItem(placement: .confirmationAction) {
                Button("nutrition.edit.save") {
                    Task {
                        isSaving = true
                        let ok = await model.save(label: String(localized: "nutrition.write.saveFood \(model.name)"))
                        isSaving = false
                        if ok {
                            onSaved?(model.savedFood)
                            dismiss()
                        }
                    }
                }
                .disabled(!model.canSave || isSaving)
            }
        }
        .alert("nutrition.error.title", isPresented: writeErrorBinding) {
            Button("action.ok") { model.writeError = nil }
        } message: {
            Text(verbatim: model.writeError?.userMessage ?? "")
        }
    }

    private var basisBinding: Binding<FoodEditorModel.Basis> {
        Binding(get: { model.basis }, set: { model.switchBasis(to: $0) })
    }

    private func valueBinding(_ nutrient: FoodNutrient) -> Binding<Double?> {
        Binding(get: { model.value(nutrient) }, set: { model.set($0, for: nutrient) })
    }

    private func portionLabel(_ index: Int) -> Binding<String> {
        Binding(
            get: { model.portions.indices.contains(index) ? model.portions[index].label : "" },
            set: { value in
                guard model.portions.indices.contains(index) else { return }
                model.portions[index].label = value
            }
        )
    }

    private func portionGrams(_ index: Int) -> Binding<Double?> {
        Binding(
            get: { model.portions.indices.contains(index) ? model.portions[index].grams : nil },
            set: { value in
                guard model.portions.indices.contains(index) else { return }
                model.portions[index].grams = value ?? 0
            }
        )
    }

    private func problemText(_ problem: FoodEditorModel.Problem) -> LocalizedStringKey {
        switch problem {
        case .missingName: return "nutrition.food.problem.name"
        case .missingKcal: return "nutrition.food.problem.kcal"
        case .kcalTooHigh: return "nutrition.food.problem.kcalHigh"
        case .macrosInvalid: return "nutrition.food.problem.macros"
        case .portionInvalid: return "nutrition.food.problem.portion"
        }
    }

    private var writeErrorBinding: Binding<Bool> {
        Binding(get: { model.writeError != nil }, set: { if !$0 { model.writeError = nil } })
    }
}
