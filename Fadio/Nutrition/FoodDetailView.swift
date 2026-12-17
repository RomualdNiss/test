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
            Form {
                Section {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(verbatim: food.name)
                            .font(.title2.weight(.bold))
                            .foregroundStyle(Color("Ink"))
                        if let brand = food.brand, !brand.isEmpty {
                            Text(verbatim: brand)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .accessibilityElement(children: .combine)
                    .accessibilityAddTraits(.isHeader)
                }

                Section("nutrition.detail.quantity") {
                    let units = PortionChoice.units(for: food)
                    if units.count > 1 {
                        Picker("nutrition.detail.unit", selection: unitBinding) {
                            ForEach(units, id: \.self) { unit in
                                Text(verbatim: NutritionText.unitName(unit)).tag(unit)
                            }
                        }
                    }
                    // Aux tailles d'accessibilité, les boutons passent au-dessus et au-dessous du champ.
                    let stepperLayout = typeSize.isAccessibilitySize
                        ? AnyLayout(VStackLayout(spacing: 12)) : AnyLayout(HStackLayout(spacing: 12))
                    stepperLayout {
                        Button {
                            choice.decrement()
                            quantity = choice.quantity
                        } label: {
                            Image(systemName: "minus")
                                .frame(width: 44, height: 44)
                        }
                        .buttonStyle(.bordered)
                        .accessibilityLabel(Text("nutrition.detail.less"))

                        NumberField(titleKey: "nutrition.detail.amount", value: $quantity,
                                    unit: choice.unit == .grams ? String(localized: "nutrition.unit.g") : nil)

                        Button {
                            choice.increment()
                            quantity = choice.quantity
                        } label: {
                            Image(systemName: "plus")
                                .frame(width: 44, height: 44)
                        }
                        .buttonStyle(.bordered)
                        .accessibilityLabel(Text("nutrition.detail.more"))
                    }
                    if case .portion = choice.unit, choice.isValid {
                        Text("nutrition.detail.equals \(Format.grams(choice.grams))")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                }

                Section {
                    let preview = choice.preview(of: food)
                    if let kcal = preview.kcal, choice.isValid {
                        LabeledContent("nutrition.detail.energy") {
                            Text(verbatim: NutritionText.kcal(kcal))
                                .monospacedDigit()
                        }
                        if let macros = NutritionText.macros(preview) {
                            Text(verbatim: macros)
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }
                    } else if food.kcalPer100g == nil {
                        Text("nutrition.detail.noValues")
                            .foregroundStyle(.secondary)
                    }
                } header: {
                    Text("nutrition.detail.preview")
                } footer: {
                    Text("nutrition.detail.preview.footer")
                }
            }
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
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .disabled(!choice.isValid || isAdding)
                .padding()
                .background(.bar)
            }
            .onChange(of: quantity) { _, newValue in
                choice.quantity = newValue ?? 0
            }
            .sensoryFeedback(.success, trigger: addedCount)
        }
        .presentationDetents([.medium, .large])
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
