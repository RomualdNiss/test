import SwiftUI
import FadioFeatures

/// Voir et modifier un repas existant.
struct MealEditView: View {
    let day: DayKey
    let mealID: String

    @Environment(\.fadioContext) private var context
    @State private var model: MealEditModel?

    var body: some View {
        NavigationStack {
            if let model {
                MealEditContent(model: model)
            } else {
                LoadingStateView()
            }
        }
        .task {
            guard model == nil else { return }
            let created = MealEditModel(context: context, day: day, mealID: mealID, labels: NutritionText.editLabels)
            model = created
            await created.load()
        }
    }
}

/// Un élément à présenter dans la feuille de quantité.
private struct ItemSelection: Identifiable {
    let item: MealItem
    var id: String { item.id.rawValue }
}

private struct MealEditContent: View {
    @Bindable var model: MealEditModel

    @Environment(AppRouter.self) private var router
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var editing: ItemSelection?
    @State private var confirmsDelete = false

    private var title: String {
        NutritionText.slotName(model.slotKey ?? "", slots: model.slots)
    }

    var body: some View {
        content
            .navigationTitle(Text(verbatim: title))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { toolbar }
            .task(id: app.syncGeneration) {
                guard app.syncGeneration > 0 else { return }
                await model.load()
            }
            .refreshable { await model.load() }
            .sheet(item: $editing) { selected in
                ItemQuantityView(item: selected.item) { choice, food in
                    await model.setGrams(choice.grams, quantity: choice.quantity, unit: choice.unitForServer, food: food,
                                         for: selected.item)
                }
            }
            .confirmationDialog("nutrition.edit.deleteMeal.title", isPresented: $confirmsDelete, titleVisibility: .visible) {
                Button("nutrition.edit.deleteMeal.confirm", role: .destructive) {
                    Task {
                        await model.deleteMeal()
                        if model.isDeleted { dismiss() }
                    }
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
        if model.isPendingSync {
            ScrollView {
                VStack(spacing: FadioSpacing.s) {
                    MascotView(pose: .nap, size: 96)
                    Text("nutrition.edit.pending.title")
                        .font(.title3.weight(.heavy))
                        .foregroundStyle(.fadioInk)
                        .multilineTextAlignment(.center)
                        .accessibilityAddTraits(.isHeader)
                    Text("nutrition.edit.pending.message")
                        .font(.subheadline)
                        .foregroundStyle(.fadioInk2)
                        .multilineTextAlignment(.center)
                }
                .padding(FadioSpacing.xl)
                .frame(maxWidth: .infinity)
            }
            .background(Color.fadioBackground.ignoresSafeArea())
        } else {
            switch model.meal {
            case .idle, .loading(nil):
                LoadingStateView()
            case .failed(let error, nil):
                ErrorStateView(message: error.userMessage) { await model.load() }
            default:
                if let meal = model.meal.value {
                    mealList(meal)
                }
            }
        }
    }

    private func mealList(_ meal: Meal) -> some View {
        List {
            if model.meal.isStale {
                Section {
                    Label("nutrition.edit.stale", systemImage: "wifi.slash")
                        .font(.footnote)
                        .foregroundStyle(.fadioInk2)
                }
                .listRowBackground(Color.fadioSurface)
            }
            Section {
                totalsSummary
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets())
            }
            Section {
                if meal.items.isEmpty {
                    Text("nutrition.edit.empty")
                        .foregroundStyle(.fadioInk2)
                }
                ForEach(meal.items) { item in
                    Button {
                        editing = ItemSelection(item: item)
                    } label: {
                        itemRow(item)
                    }
                    .buttonStyle(.plain)
                    .swipeActions {
                        Button(role: .destructive) {
                            Task { await model.delete(item) }
                        } label: {
                            Label("nutrition.action.delete", systemImage: "trash")
                        }
                    }
                    .accessibilityAction(named: Text("nutrition.action.delete")) {
                        Task { await model.delete(item) }
                    }
                }
                Button {
                    router.present(.nutrition(.logMeal(day: model.day, slotKey: meal.mealSlotKey, query: nil)))
                } label: {
                    Label("nutrition.edit.addFood", systemImage: "plus")
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(.fadioVioletText)
                        .frame(minHeight: 44)
                }
            }
            .listRowBackground(Color.fadioSurface)
        }
        .fadioGroupedBackground()
    }

    /// Le total du repas en carte : kcal en grand, barre des macros, grammes P/G/L.
    private var totalsSummary: some View {
        FadioCard(spacing: FadioSpacing.xs) {
            Text("nutrition.edit.total")
                .font(.caption.weight(.bold))
                .textCase(.uppercase)
                .foregroundStyle(.fadioInk2)
                .accessibilityAddTraits(.isHeader)
            if let totals = model.displayedTotals {
                if let kcal = totals.kcal {
                    Text(verbatim: NutritionText.kcal(kcal))
                        .font(.title.weight(.heavy).monospacedDigit())
                        .foregroundStyle(.fadioInk)
                        .accessibilityLabel(Text("nutrition.detail.energy"))
                        .accessibilityValue(Text(verbatim: NutritionText.kcal(kcal)))
                }
                FadioMacroStack(protein: MacroKey.protein.grams(in: totals), carbs: MacroKey.carbs.grams(in: totals),
                                fat: MacroKey.fat.grams(in: totals), height: 8)
                ItemMacrosLine(values: totals)
            } else {
                Label("nutrition.edit.recomputing", systemImage: "hourglass")
                    .font(.subheadline)
                    .foregroundStyle(.fadioInk2)
            }
        }
    }

    private func itemRow(_ item: MealItem) -> some View {
        HStack(alignment: .center, spacing: FadioSpacing.s) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 4) {
                    Text(verbatim: item.name ?? String(localized: "nutrition.edit.unnamed"))
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.fadioInk)
                    if let grams = item.grams {
                        Text(verbatim: "· \(quantityText(item, grams: grams))")
                            .font(.subheadline)
                            .foregroundStyle(.fadioInk2)
                    }
                }
                ItemMacrosLine(values: item.nutrition)
            }
            Spacer(minLength: FadioSpacing.xs)
            if model.pendingItemIDs.contains(item.id.rawValue) {
                Image(systemName: "hourglass")
                    .foregroundStyle(.fadioInk3)
                    .accessibilityLabel(Text("nutrition.edit.recomputing"))
            } else if let kcal = item.kcal {
                Text(verbatim: NutritionText.kcal(kcal))
                    .font(.subheadline.monospacedDigit())
                    .foregroundStyle(.fadioInk2)
            }
        }
        .frame(minHeight: 52)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityHint(Text("nutrition.edit.item.hint"))
    }

    private func quantityText(_ item: MealItem, grams: Double) -> String {
        let choice = PortionChoice.recorded(item, food: item.referenceFood)
        guard case .portion(let portion) = choice.unit else { return Format.grams(grams) }
        let count = choice.quantity.formatted(.number.precision(.fractionLength(0...2)))
        return "\(count) × \(NutritionText.portionName(portion)) · \(Format.grams(grams))"
    }

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        ToolbarItem(placement: .cancellationAction) {
            Button("action.done") { dismiss() }
        }
        ToolbarItem(placement: .primaryAction) {
            if !model.isPendingSync, model.meal.value != nil {
                Menu {
                    Picker("nutrition.edit.move", selection: slotBinding) {
                        ForEach(model.slots, id: \.key) { slot in
                            Text(verbatim: NutritionText.slotName(slot.key, slots: model.slots)).tag(slot.key)
                        }
                    }
                    Button(role: .destructive) {
                        confirmsDelete = true
                    } label: {
                        Label("nutrition.edit.deleteMeal", systemImage: "trash")
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
                .accessibilityLabel(Text("nutrition.edit.more"))
            }
        }
    }

    private var slotBinding: Binding<String> {
        Binding(get: { model.slotKey ?? "" }, set: { key in Task { await model.move(to: key) } })
    }

    private var writeErrorBinding: Binding<Bool> {
        Binding(get: { model.writeError != nil }, set: { if !$0 { model.writeError = nil } })
    }
}

/// Un élément du repas : sa dose (grammes ou portions) et sa fiche complète.
private struct ItemQuantityView: View {
    let item: MealItem
    let onSave: (PortionChoice, Food?) async -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var choice: PortionChoice
    @State private var isSaving = false
    @State private var isEditing = false
    @State private var corrected: Food?

    init(item: MealItem, onSave: @escaping (PortionChoice, Food?) async -> Void) {
        self.item = item
        self.onSave = onSave
        _choice = State(initialValue: PortionChoice.recorded(item, food: item.referenceFood))
    }

    private var food: Food { item.referenceFood }
    private var values: NutritionValues {
        NutritionJournal.scaled(item.nutrition, from: item.grams ?? 100, to: choice.grams)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: FadioSpacing.m) {
                    VStack(alignment: .leading, spacing: 4) {
                        if let brand = item.brand, !brand.isEmpty {
                            Text(verbatim: brand)
                                .font(.subheadline)
                                .foregroundStyle(.fadioInk2)
                        }
                        Text(verbatim: NutritionText.kcal(values.kcal ?? 0))
                            .font(.largeTitle.weight(.heavy).monospacedDigit())
                            .foregroundStyle(.fadioInk)
                    }
                    .accessibilityElement(children: .combine)
                    PortionQuantityCard(choice: $choice, units: PortionChoice.units(for: food))
                    MacroTiles(values: values)
                    FoodRatingCard(food: food)
                    Per100Card(food: food) { isEditing = true }
                    Text("nutrition.edit.quantity.footer")
                        .font(.footnote)
                        .foregroundStyle(.fadioInk2)
                }
                .padding(FadioSpacing.m)
            }
            .scrollDismissesKeyboard(.interactively)
            .keyboardDoneButton()
            .background(Color.fadioBackground.ignoresSafeArea())
            .navigationTitle(Text(verbatim: item.name ?? String(localized: "nutrition.edit.unnamed")))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("action.cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("nutrition.edit.save") {
                        isSaving = true
                        Task {
                            await onSave(choice, nil)
                            dismiss()
                        }
                    }
                    .disabled(!choice.isValid || isSaving)
                }
            }
            .sheet(isPresented: $isEditing, onDismiss: {
                guard let corrected, choice.isValid else { return }
                isSaving = true
                Task {
                    await onSave(choice, corrected)
                    dismiss()
                }
            }) {
                FoodEditorView(food: food, barcode: nil) { corrected = $0 }
            }
        }
        .presentationDetents([.medium, .large])
    }
}
