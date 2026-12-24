import SwiftUI
import FadioFeatures

/// Le détail d'un aliment déjà noté (maquette `foodHTML`) : quantité en grammes ou en portions, kcal en grand,
/// macros (avec la part de l'objectif du jour), Nutri-Score estimé, valeurs pour 100 g ; enregistrer, déplacer, supprimer.
struct MealItemDetailView: View {
    let item: JournalItem
    let day: DayKey
    let dayMeals: [Meal]
    let slots: [MealSlot]
    let goals: DayEnergy?

    @Environment(NutritionHomeModel.self) private var home
    @Environment(\.dismiss) private var dismiss

    @State private var choice: PortionChoice
    @State private var busy = false
    @State private var confirmDelete = false
    @State private var isEditing = false
    @State private var corrected: Food?

    init(item: JournalItem, day: DayKey, dayMeals: [Meal], slots: [MealSlot], goals: DayEnergy?) {
        self.item = item
        self.day = day
        self.dayMeals = dayMeals
        self.slots = slots
        self.goals = goals
        _choice = State(initialValue: PortionChoice.recorded(item.item, food: item.item.referenceFood))
    }

    private var food: Food { item.item.referenceFood }
    private var originalGrams: Double { item.item.grams ?? 100 }
    private var currentGrams: Double { choice.grams }
    private var values: NutritionValues {
        NutritionJournal.scaled(item.nutrition, from: originalGrams, to: currentGrams)
    }
    private var name: String { item.item.name ?? String(localized: "nutrition.edit.unnamed") }
    private var hasChanged: Bool { abs(currentGrams - originalGrams) >= 0.5 }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: FadioSpacing.m) {
                    header
                    PortionQuantityCard(choice: $choice, units: PortionChoice.units(for: food))
                    MacroTiles(values: values, goals: goals)
                    FoodRatingCard(food: food)
                    Per100Card(food: food) { isEditing = true }
                    actions
                }
                .padding(FadioSpacing.m)
            }
            .scrollDismissesKeyboard(.interactively)
            .keyboardDoneButton()
            .background(Color.fadioBackground.ignoresSafeArea())
            .navigationTitle(Text(verbatim: name))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("action.cancel") { dismiss() }
                }
            }
            .disabled(busy)
            // La fiche corrigée remplace aussitôt celle de la ligne : ses valeurs du jour sont recalculées.
            .sheet(isPresented: $isEditing, onDismiss: {
                guard let corrected, choice.isValid else { return }
                Task {
                    await run {
                        await home.setGrams(currentGrams, quantity: choice.quantity, unit: choice.unitForServer, food: corrected, for: item)
                    }
                }
            }) {
                FoodEditorView(food: food, barcode: nil) { corrected = $0 }
            }
            .confirmationDialog("nutrition.item.delete.title", isPresented: $confirmDelete, titleVisibility: .visible) {
                Button("nutrition.action.delete", role: .destructive) {
                    Task { await run { await home.delete(item) } }
                }
            } message: {
                Text("nutrition.item.delete.message \(name)")
            }
        }
        .presentationDetents([.medium, .large])
    }

    // MARK: Parties

    private var header: some View {
        VStack(alignment: .leading, spacing: 4) {
            if let brand = item.item.brand, !brand.isEmpty {
                Text(verbatim: brand)
                    .font(.subheadline)
                    .foregroundStyle(.fadioInk2)
            }
            Text(verbatim: NutritionText.kcal(values.kcal ?? 0))
                .font(.largeTitle.weight(.heavy).monospacedDigit())
                .foregroundStyle(.fadioInk)
            Text(verbatim: NutritionText.slotName(item.slotKey, slots: slots))
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.fadioInk2)
            FadioMacroStack(protein: MacroKey.protein.grams(in: values), carbs: MacroKey.carbs.grams(in: values),
                            fat: MacroKey.fat.grams(in: values), height: 10)
                .padding(.top, 4)
        }
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private var actions: some View {
        VStack(spacing: FadioSpacing.xs) {
            if hasChanged {
                Button {
                    Task { await run { await home.setGrams(currentGrams, quantity: choice.quantity, unit: choice.unitForServer, for: item) } }
                } label: {
                    Text("nutrition.item.save")
                }
                .buttonStyle(.fadioPrimary)
                .disabled(!choice.isValid)
            }
            Menu {
                ForEach(slots.filter { $0.key != item.slotKey }, id: \.key) { slot in
                    Button(NutritionText.slotName(slot.key, slots: slots)) {
                        Task {
                            await run {
                                await home.move(item, grams: hasChanged ? currentGrams : nil, to: slot.key, day: day, dayMeals: dayMeals)
                            }
                        }
                    }
                }
            } label: {
                Label("nutrition.item.move", systemImage: "arrow.left.arrow.right")
            }
            .buttonStyle(.fadioSecondaryWide)
            Button(role: .destructive) {
                confirmDelete = true
            } label: {
                Label("nutrition.action.delete", systemImage: "trash")
            }
            .buttonStyle(FadioSecondaryButtonStyle(color: .fadioCoral, textColor: .fadioCoralText, expands: true))
        }
    }

    private func run(_ work: () async -> Bool) async {
        busy = true
        let ok = await work()
        busy = false
        if ok {
            Haptics.success()
            dismiss()
        } else {
            Haptics.warning()
        }
    }
}
