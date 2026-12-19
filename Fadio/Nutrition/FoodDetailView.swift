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

                // Le Nutri-Score estimé et les alertes douces (pour 100 g), seulement si les valeurs le permettent.
                let grade = NutriScore.grade(of: food)
                let alerts = FoodAlert.alerts(for: food)
                if grade != nil || !alerts.isEmpty {
                    Section {
                        if let grade {
                            NutriScoreStrip(grade: grade)
                        }
                        ForEach(alerts, id: \.self) { alert in
                            Label {
                                Text(alert.title)
                            } icon: {
                                Image(systemName: "exclamationmark.triangle.fill")
                                    .foregroundStyle(.fadioCoral)
                            }
                            .font(.subheadline)
                        }
                    } footer: {
                        if grade != nil {
                            Text("nutrition.nutriscore.footer")
                        }
                    }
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
                .buttonStyle(.fadioPrimary)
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

extension FoodAlert {
    var title: LocalizedStringKey {
        switch self {
        case .sugar: return "nutrition.alert.sugar"
        case .saturatedFat: return "nutrition.alert.saturatedFat"
        case .salt: return "nutrition.alert.salt"
        }
    }
}
