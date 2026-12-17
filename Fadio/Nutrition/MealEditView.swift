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
                ItemQuantityView(item: selected.item) { grams in
                    await model.setGrams(grams, for: selected.item)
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
            ContentUnavailableView {
                Label("nutrition.edit.pending.title", systemImage: "arrow.triangle.2.circlepath")
            } description: {
                Text("nutrition.edit.pending.message")
            }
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
                        .foregroundStyle(.secondary)
                }
            }
            Section {
                if meal.items.isEmpty {
                    Text("nutrition.edit.empty")
                        .foregroundStyle(.secondary)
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
                        .frame(minHeight: 44)
                }
            }
            Section("nutrition.edit.total") {
                if let totals = model.displayedTotals {
                    if let kcal = totals.kcal {
                        LabeledContent("nutrition.detail.energy") {
                            Text(verbatim: NutritionText.kcal(kcal)).monospacedDigit()
                        }
                    }
                    if let macros = NutritionText.macros(totals) {
                        Text(verbatim: macros)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                } else {
                    Label("nutrition.edit.recomputing", systemImage: "hourglass")
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    private func itemRow(_ item: MealItem) -> some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: item.name ?? String(localized: "nutrition.edit.unnamed"))
                    .foregroundStyle(Color("Ink"))
                if let grams = item.grams {
                    Text(verbatim: quantityText(item, grams: grams))
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            Spacer()
            if model.pendingItemIDs.contains(item.id.rawValue) {
                Image(systemName: "hourglass")
                    .foregroundStyle(.secondary)
                    .accessibilityLabel(Text("nutrition.edit.recomputing"))
            } else if let kcal = item.kcal {
                Text(verbatim: NutritionText.kcal(kcal))
                    .font(.footnote.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
        }
        .frame(minHeight: 44)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityHint(Text("nutrition.edit.item.hint"))
    }

    private func quantityText(_ item: MealItem, grams: Double) -> String {
        if let quantity = item.quantity, let unit = item.quantityUnit, !unit.isEmpty {
            return "\(quantity.formatted(.number.precision(.fractionLength(0...2)))) \(unit) · \(Format.grams(grams))"
        }
        return Format.grams(grams)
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

/// Changer le poids d'un élément de repas.
private struct ItemQuantityView: View {
    let item: MealItem
    let onSave: (Double) async -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var grams: Double?

    init(item: MealItem, onSave: @escaping (Double) async -> Void) {
        self.item = item
        self.onSave = onSave
        _grams = State(initialValue: item.grams)
    }

    private var isValid: Bool { (grams ?? 0) > 0 && (grams ?? 0) <= 10_000 }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    NumberField(titleKey: "nutrition.freeform.grams", value: $grams, unit: String(localized: "nutrition.unit.g"))
                    HStack {
                        ForEach([-50.0, -10, 10, 50], id: \.self) { delta in
                            Button {
                                grams = max(1, (grams ?? 0) + delta)
                            } label: {
                                Text(verbatim: delta > 0 ? "+\(Int(delta))" : "\(Int(delta))")
                                    .frame(maxWidth: .infinity, minHeight: 44)
                            }
                            .buttonStyle(.bordered)
                            .accessibilityLabel(delta > 0 ? Text("nutrition.edit.addGrams \(Int(delta))") : Text("nutrition.edit.removeGrams \(Int(-delta))"))
                        }
                    }
                } footer: {
                    Text("nutrition.edit.quantity.footer")
                }
            }
            .navigationTitle(Text(verbatim: item.name ?? String(localized: "nutrition.edit.unnamed")))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("action.cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("nutrition.edit.save") {
                        Task {
                            if let grams { await onSave(grams) }
                            dismiss()
                        }
                    }
                    .disabled(!isValid)
                }
            }
        }
        .presentationDetents([.medium])
    }
}
