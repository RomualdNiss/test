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

/// Créer ou modifier un aliment perso (valeurs pour 100 g).
struct FoodEditorView: View {
    let food: Food?
    let barcode: String?
    /// Appelé avec l'aliment enregistré (pour l'ajouter aussitôt à un repas).
    var onSaved: ((Food) -> Void)?

    @Environment(\.fadioContext) private var context
    @State private var model: FoodEditorModel?

    var body: some View {
        NavigationStack {
            if let model {
                FoodEditorContent(model: model, onSaved: onSaved)
            } else {
                LoadingStateView()
            }
        }
        .task {
            guard model == nil else { return }
            model = FoodEditorModel(context: context, food: food, barcode: barcode)
        }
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
                NumberField(titleKey: "nutrition.freeform.kcal", value: $model.kcalPer100g, unit: String(localized: "nutrition.unit.kcal"))
                NumberField(titleKey: "nutrition.freeform.protein", value: $model.proteinPer100g, unit: String(localized: "nutrition.unit.g"))
                NumberField(titleKey: "nutrition.freeform.carbs", value: $model.carbsPer100g, unit: String(localized: "nutrition.unit.g"))
                NumberField(titleKey: "nutrition.food.sugar", value: $model.sugarPer100g, unit: String(localized: "nutrition.unit.g"))
                NumberField(titleKey: "nutrition.freeform.fat", value: $model.fatPer100g, unit: String(localized: "nutrition.unit.g"))
                NumberField(titleKey: "nutrition.food.fiber", value: $model.fiberPer100g, unit: String(localized: "nutrition.unit.g"))
            } header: {
                Text("nutrition.food.per100g")
            }
            .listRowBackground(Color.fadioSurface)
            Section {
                NumberField(titleKey: "nutrition.food.serving", value: $model.servingSizeG, unit: String(localized: "nutrition.unit.g"))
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
