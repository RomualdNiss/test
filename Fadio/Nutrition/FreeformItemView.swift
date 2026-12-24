import SwiftUI
import FadioFeatures

/// Saisie libre d'un élément (sans aliment du catalogue) : nom, poids, valeurs connues.
struct FreeformItemView: View {
    let slotName: String
    let onAdd: (_ name: String, _ grams: Double, _ kcal: Double?, _ protein: Double?, _ carbs: Double?, _ fat: Double?) async -> Bool

    @Environment(\.dismiss) private var dismiss
    @State private var name: String
    @State private var grams: Double? = 100
    @State private var kcal: Double?
    @State private var protein: Double?
    @State private var carbs: Double?
    @State private var fat: Double?
    @State private var isAdding = false

    init(initialName: String, slotName: String,
         onAdd: @escaping (String, Double, Double?, Double?, Double?, Double?) async -> Bool) {
        self.slotName = slotName
        self.onAdd = onAdd
        _name = State(initialValue: initialName)
    }

    private var canAdd: Bool {
        !name.trimmingCharacters(in: .whitespaces).isEmpty && (grams ?? 0) > 0 && (grams ?? 0) <= 10_000
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("nutrition.freeform.name", text: $name)
                        .frame(minHeight: 44)
                    NumberField(titleKey: "nutrition.freeform.grams", value: $grams, unit: String(localized: "nutrition.unit.g"))
                }
                .listRowBackground(Color.fadioSurface)
                Section {
                    NumberField(titleKey: "nutrition.freeform.kcal", value: $kcal, unit: String(localized: "nutrition.unit.kcal"))
                    NumberField(titleKey: "nutrition.freeform.protein", value: $protein, unit: String(localized: "nutrition.unit.g"))
                    NumberField(titleKey: "nutrition.freeform.carbs", value: $carbs, unit: String(localized: "nutrition.unit.g"))
                    NumberField(titleKey: "nutrition.freeform.fat", value: $fat, unit: String(localized: "nutrition.unit.g"))
                } header: {
                    Text("nutrition.freeform.values")
                } footer: {
                    Text("nutrition.freeform.values.footer")
                }
                .listRowBackground(Color.fadioSurface)
                if hasMacros {
                    Section {
                        VStack(alignment: .leading, spacing: FadioSpacing.xs) {
                            FadioMacroStack(protein: protein ?? 0, carbs: carbs ?? 0, fat: fat ?? 0, height: 8)
                            ItemMacrosLine(values: values)
                        }
                        .padding(.vertical, FadioSpacing.xxs)
                    }
                    .listRowBackground(Color.fadioSurface)
                }
            }
            .fadioGroupedBackground()
            .scrollDismissesKeyboard(.interactively)
            .keyboardDoneButton()
            .navigationTitle("nutrition.freeform.title")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("action.cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("nutrition.freeform.add") {
                        Task { await add() }
                    }
                    .disabled(!canAdd || isAdding)
                }
            }
            .safeAreaInset(edge: .bottom) {
                Button {
                    Task { await add() }
                } label: {
                    if isAdding {
                        ProgressView().tint(Color.white)
                    } else {
                        Text("nutrition.detail.add \(slotName)")
                    }
                }
                .buttonStyle(.fadioPrimary)
                .disabled(!canAdd || isAdding)
                .padding(.horizontal, FadioSpacing.m)
                .padding(.vertical, FadioSpacing.s)
                .background(.bar)
            }
        }
    }

    private var hasMacros: Bool { protein != nil || carbs != nil || fat != nil }

    private var values: NutritionValues {
        NutritionValues(kcal: kcal, protein: protein, carbs: carbs, fat: fat)
    }

    private func add() async {
        guard let grams, !isAdding else { return }
        isAdding = true
        let ok = await onAdd(name, grams, kcal, protein, carbs, fat)
        isAdding = false
        if ok {
            Haptics.success()
            dismiss()
        } else {
            Haptics.warning()
        }
    }
}
