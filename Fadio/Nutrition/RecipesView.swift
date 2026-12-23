import SwiftUI
import FadioFeatures

/// Mes recettes.
struct RecipesView: View {
    @Environment(\.fadioContext) private var context
    @State private var model: RecipesModel?

    var body: some View {
        NavigationStack {
            if let model {
                RecipesContent(model: model)
            } else {
                LoadingStateView()
            }
        }
        .task {
            guard model == nil else { return }
            let created = RecipesModel(context: context)
            model = created
            await created.load()
        }
    }
}

/// Une recette à éditer (nil = nouvelle).
private struct RecipeEditing: Identifiable {
    let recipe: Recipe?
    let id = UUID()
}

private struct RecipesContent: View {
    @Bindable var model: RecipesModel

    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var editing: RecipeEditing?
    @State private var pendingDelete: Recipe?

    var body: some View {
        content
            .navigationTitle("nutrition.recipes.title")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("action.done") { dismiss() }
                }
                ToolbarItem(placement: .primaryAction) {
                    Button {
                        editing = RecipeEditing(recipe: nil)
                    } label: {
                        Image(systemName: "plus")
                    }
                    .accessibilityLabel(Text("nutrition.recipes.new"))
                }
            }
            .task(id: app.syncGeneration) {
                guard app.syncGeneration > 0 else { return }
                await model.load()
            }
            .refreshable { await model.load() }
            .sheet(item: $editing) { item in
                RecipeEditorView(recipe: item.recipe)
            }
            .confirmationDialog("nutrition.recipes.delete.title", isPresented: deleteBinding, titleVisibility: .visible,
                                presenting: pendingDelete) { recipe in
                Button("nutrition.recipes.delete.confirm", role: .destructive) {
                    Task { await model.delete(recipe, label: String(localized: "nutrition.write.deleteRecipe \(recipe.name)")) }
                }
            }
            .alert("nutrition.error.title", isPresented: writeErrorBinding) {
                Button("action.ok") { model.writeError = nil }
            } message: {
                Text(verbatim: model.writeError?.userMessage ?? "")
            }
    }

    @ViewBuilder
    private var content: some View {
        switch model.recipes {
        case .idle, .loading(nil):
            LoadingStateView()
        case .failed(let error, nil):
            ErrorStateView(message: error.userMessage) { await model.load() }
        default:
            let recipes = model.recipes.value ?? []
            if recipes.isEmpty {
                ScrollView {
                    VStack(spacing: FadioSpacing.s) {
                        MascotView(pose: .tip, size: 96)
                        Text("nutrition.recipes.empty.title")
                            .font(.title3.weight(.heavy))
                            .foregroundStyle(.fadioInk)
                            .multilineTextAlignment(.center)
                            .accessibilityAddTraits(.isHeader)
                        Text("nutrition.recipes.empty.message")
                            .font(.subheadline)
                            .foregroundStyle(.fadioInk2)
                            .multilineTextAlignment(.center)
                        Button {
                            editing = RecipeEditing(recipe: nil)
                        } label: {
                            Label("nutrition.recipes.new", systemImage: "plus")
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
                List {
                    if model.recipes.isStale {
                        Label("nutrition.edit.stale", systemImage: "wifi.slash")
                            .font(.footnote)
                            .foregroundStyle(.fadioInk2)
                            .listRowBackground(Color.fadioSurface)
                    }
                    ForEach(recipes, id: \.id) { recipe in
                        Button {
                            editing = RecipeEditing(recipe: recipe)
                        } label: {
                            HStack(alignment: .center, spacing: FadioSpacing.s) {
                                FadioIconBadge(systemName: "book.closed.fill", color: .fadioCoral, size: 32)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(verbatim: recipe.name)
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(.fadioInk)
                                    HStack(spacing: 4) {
                                        Text("nutrition.recipes.ingredients \(recipe.ingredients.count)")
                                        if let kcal = recipe.kcalPer100g {
                                            Text(verbatim: "·")
                                            Text("nutrition.per100g \(Format.whole(kcal))")
                                                .monospacedDigit()
                                        }
                                    }
                                    .font(.caption)
                                    .foregroundStyle(.fadioInk2)
                                    if recipe.kcalPer100g != nil {
                                        ItemMacrosLine(values: NutritionText.food(from: recipe).per100gValues)
                                    }
                                }
                                Spacer(minLength: FadioSpacing.xs)
                                Image(systemName: "chevron.right")
                                    .font(.caption.weight(.bold))
                                    .foregroundStyle(.fadioInk3)
                                    .accessibilityHidden(true)
                            }
                            .frame(maxWidth: .infinity, minHeight: 52, alignment: .leading)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityElement(children: .combine)
                        .swipeActions {
                            Button(role: .destructive) {
                                pendingDelete = recipe
                            } label: {
                                Label("nutrition.action.delete", systemImage: "trash")
                            }
                        }
                        .accessibilityAction(named: Text("nutrition.action.delete")) { pendingDelete = recipe }
                        .listRowBackground(Color.fadioSurface)
                    }
                }
                .fadioGroupedBackground()
            }
        }
    }

    private var deleteBinding: Binding<Bool> {
        Binding(get: { pendingDelete != nil }, set: { if !$0 { pendingDelete = nil } })
    }

    private var writeErrorBinding: Binding<Bool> {
        Binding(get: { model.writeError != nil }, set: { if !$0 { model.writeError = nil } })
    }
}

/// Créer ou modifier une recette.
struct RecipeEditorView: View {
    let recipe: Recipe?
    /// Une recette connue seulement comme aliment : elle est relue avant l'édition.
    var recipeID: FlexibleID?

    @Environment(\.fadioContext) private var context
    @Environment(\.dismiss) private var dismiss
    @State private var model: RecipeEditorModel?
    @State private var loadError: APIError?

    var body: some View {
        NavigationStack {
            if let model {
                RecipeEditorContent(model: model)
            } else if let loadError {
                ErrorStateView(message: loadError.userMessage) { await prepare() }
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("action.cancel") { dismiss() }
                        }
                    }
            } else {
                LoadingStateView()
            }
        }
        .task { await prepare() }
    }

    private func prepare() async {
        guard model == nil else { return }
        loadError = nil
        // La liste peut ne pas donner les ingrédients : on relit la recette complète.
        var full = recipe
        if let id = recipe?.id ?? recipeID {
            do {
                let fresh: Fresh<LenientObject<Recipe>> = try await context.reader.fetch(Endpoints.recipe(id: id))
                full = fresh.value.value
            } catch {
                // Sans la recette, l'éditeur s'ouvrirait vide et en créerait une deuxième.
                if full == nil {
                    loadError = MealLogModel.apiError(error)
                    return
                }
            }
        }
        model = RecipeEditorModel(context: context, recipe: full)
    }
}

private struct RecipeEditorContent: View {
    @Bindable var model: RecipeEditorModel

    @Environment(\.dismiss) private var dismiss
    @State private var picksIngredient = false
    @State private var isSaving = false

    var body: some View {
        Form {
            Section {
                TextField("nutrition.recipe.name", text: $model.name)
                    .frame(minHeight: 44)
                NumberField(titleKey: "nutrition.recipe.servings", value: $model.servings)
            }
            .listRowBackground(Color.fadioSurface)
            Section {
                ForEach($model.ingredients) { $row in
                    HStack {
                        Text(verbatim: row.name)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        NumberField(titleKey: "nutrition.recipe.grams", value: gramsBinding($row),
                                    unit: String(localized: "nutrition.unit.g"))
                            .frame(maxWidth: 140)
                    }
                    .disabled(model.ingredientsAreLocked)
                    .deleteDisabled(model.ingredientsAreLocked)
                    .moveDisabled(model.ingredientsAreLocked)
                }
                .onDelete { offsets in
                    for index in offsets.sorted(by: >) { model.remove(model.ingredients[index].id) }
                }
                .onMove { source, destination in
                    model.move(fromOffsets: source, toOffset: destination)
                }
                if !model.ingredientsAreLocked {
                    Button {
                        picksIngredient = true
                    } label: {
                        Label("nutrition.recipe.addIngredient", systemImage: "plus")
                            .frame(minHeight: 44)
                    }
                }
            } header: {
                Text("nutrition.recipe.ingredients")
            } footer: {
                if model.ingredientsAreLocked {
                    // Des ingrédients sans aliment ne s'affichent pas ici : les modifier les effacerait.
                    Text("nutrition.recipe.locked \(model.hiddenIngredientCount)")
                } else if model.totalGrams > 0 {
                    Text("nutrition.recipe.total \(Format.grams(model.totalGrams))")
                        .monospacedDigit()
                }
            }
            .listRowBackground(Color.fadioSurface)
        }
        .fadioGroupedBackground()
        .scrollDismissesKeyboard(.interactively)
        .navigationTitle(model.isNew ? LocalizedStringKey("nutrition.recipe.new") : LocalizedStringKey("nutrition.recipe.edit"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("action.cancel") { dismiss() }
            }
            ToolbarItem(placement: .confirmationAction) {
                Button("nutrition.edit.save") {
                    Task {
                        isSaving = true
                        let ok = await model.save(labels: NutritionText.writeLabels,
                                                  recipeLabel: String(localized: "nutrition.write.saveRecipe \(model.trimmedName)"))
                        isSaving = false
                        if ok { dismiss() }
                    }
                }
                .disabled(!model.canSave || isSaving)
            }
            ToolbarItem(placement: .bottomBar) {
                EditButton()
            }
        }
        .sheet(isPresented: $picksIngredient) {
            FoodPickerView { food in
                model.add(food)
            }
        }
        .alert("nutrition.error.title", isPresented: writeErrorBinding) {
            Button("action.ok") { model.writeError = nil }
        } message: {
            Text(verbatim: model.writeError?.userMessage ?? "")
        }
    }

    private func gramsBinding(_ row: Binding<IngredientRow>) -> Binding<Double?> {
        Binding(get: { row.wrappedValue.grams }, set: { row.wrappedValue.grams = $0 ?? 0 })
    }

    private var writeErrorBinding: Binding<Bool> {
        Binding(get: { model.writeError != nil }, set: { if !$0 { model.writeError = nil } })
    }
}

/// Choisir un aliment (ingrédient d'une recette) : recherche et historique.
struct FoodPickerView: View {
    let onPick: (Food) -> Void

    @Environment(\.fadioContext) private var context
    @Environment(\.dismiss) private var dismiss
    @State private var model: MealLogModel?

    var body: some View {
        NavigationStack {
            Group {
                if let model {
                    FoodPickerList(model: model) { food in
                        onPick(food)
                        dismiss()
                    }
                } else {
                    LoadingStateView()
                }
            }
            .navigationTitle("nutrition.picker.title")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("action.cancel") { dismiss() }
                }
            }
        }
        .task {
            guard model == nil else { return }
            let created = MealLogModel(context: context, day: context.today, slotKey: nil, query: nil)
            model = created
            await created.loadHistory()
        }
    }
}

private struct FoodPickerList: View {
    @Bindable var model: MealLogModel
    let pick: (Food) -> Void

    var body: some View {
        List {
            if model.trimmedQuery.isEmpty {
                Section("nutrition.log.recent") {
                    ForEach(model.recent.value ?? [], id: \.food.stableKey) { item in
                        Button { pick(item.food) } label: { FoodRow(food: item.food) }
                            .buttonStyle(.plain)
                    }
                }
                .listRowBackground(Color.fadioSurface)
            } else {
                Section("nutrition.log.results") {
                    if model.results.isLoading {
                        ProgressView()
                            .frame(maxWidth: .infinity)
                    } else if let error = model.results.error {
                        Text(verbatim: error.userMessage).foregroundStyle(.fadioInk2)
                    }
                    ForEach(model.results.value ?? [], id: \.stableKey) { food in
                        Button { pick(food) } label: { FoodRow(food: food) }
                            .buttonStyle(.plain)
                    }
                    if model.canSearchExternally {
                        Button {
                            Task { await model.searchExternally() }
                        } label: {
                            Label("nutrition.log.searchOFF", systemImage: "globe")
                                .font(.subheadline.weight(.bold))
                                .foregroundStyle(.fadioVioletText)
                                .frame(minHeight: 44)
                        }
                    }
                }
                .listRowBackground(Color.fadioSurface)
            }
        }
        .fadioGroupedBackground()
        .searchable(text: $model.query, placement: .navigationBarDrawer(displayMode: .always),
                    prompt: Text("nutrition.log.search.prompt"))
        .task(id: model.query) {
            try? await Task.sleep(for: .milliseconds(350))
            guard !Task.isCancelled else { return }
            await model.search()
        }
    }
}
