import SwiftUI
import FadioFeatures

/// Le détail d'un aliment déjà noté (maquette `foodHTML`) : quantité ±10 g, kcal en grand,
/// macros (avec la part de l'objectif du jour), fibres, sucres, sel ; enregistrer, déplacer, supprimer.
struct MealItemDetailView: View {
    let item: JournalItem
    let day: DayKey
    let dayMeals: [Meal]
    let slots: [MealSlot]
    let goals: DayEnergy?

    @Environment(NutritionHomeModel.self) private var home
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize

    @State private var grams: Double?
    @State private var busy = false
    @State private var confirmDelete = false

    private var originalGrams: Double { item.item.grams ?? 100 }
    private var currentGrams: Double { grams ?? originalGrams }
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
                    quantity
                    macros
                    micros
                    actions
                }
                .padding(FadioSpacing.m)
            }
            .background(Color.fadioBackground.ignoresSafeArea())
            .navigationTitle(Text(verbatim: name))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("action.cancel") { dismiss() }
                }
            }
            .disabled(busy)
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

    private var quantity: some View {
        FadioCard {
            Text("nutrition.item.quantity")
                .font(.headline)
            HStack(spacing: FadioSpacing.s) {
                stepButton(-10, symbol: "minus", label: "nutrition.item.less")
                Text(verbatim: Format.grams(currentGrams))
                    .font(.title2.weight(.heavy).monospacedDigit())
                    .frame(maxWidth: .infinity)
                    .accessibilityLabel(Text("nutrition.item.quantity"))
                    .accessibilityValue(Text(verbatim: Format.grams(currentGrams)))
                    .accessibilityAdjustableAction { direction in
                        switch direction {
                        case .increment: change(by: 10)
                        case .decrement: change(by: -10)
                        @unknown default: break
                        }
                    }
                stepButton(10, symbol: "plus", label: "nutrition.item.more")
            }
        }
    }

    private func stepButton(_ delta: Double, symbol: String, label: LocalizedStringKey) -> some View {
        Button {
            change(by: delta)
        } label: {
            Image(systemName: symbol)
        }
        .buttonStyle(FadioIconButtonStyle())
        .accessibilityLabel(Text(label))
    }

    private func change(by delta: Double) {
        let next = max(currentGrams + delta, 5)
        grams = next
        Haptics.selection()
    }

    private var macros: some View {
        let columns = typeSize.isAccessibilitySize
            ? [GridItem(.flexible())]
            : Array(repeating: GridItem(.flexible(), spacing: FadioSpacing.xs), count: 3)
        return LazyVGrid(columns: columns, spacing: FadioSpacing.xs) {
            ForEach(MacroKey.allCases, id: \.self) { macro in
                macroColumn(macro)
            }
        }
    }

    private func macroColumn(_ macro: MacroKey) -> some View {
        let value = macro.grams(in: values)
        let share = NutritionJournal.dayShare(value, goal: goal(for: macro))
        return VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 4) {
                MacroDot(macro: macro)
                Text(macro.name)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.fadioInk2)
            }
            Text(verbatim: NutritionText.preciseGrams(value))
                .font(.title3.weight(.heavy).monospacedDigit())
                .foregroundStyle(macro.kind.text)
            if let share {
                Text("nutrition.item.dayShare \(Format.whole(share * 100))")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.fadioInk3)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(FadioSpacing.s)
        .background(Color.fadioSurface, in: RoundedRectangle(cornerRadius: FadioRadius.control, style: .continuous))
        .accessibilityElement(children: .combine)
    }

    private func goal(for macro: MacroKey) -> Double? {
        switch macro {
        case .protein: return goals?.proteinGoal
        case .carbs: return goals?.carbsGoal
        case .fat: return goals?.fatGoal
        }
    }

    @ViewBuilder
    private var micros: some View {
        let known = MicroNutrient.allCases.compactMap { nutrient -> (MicroNutrient, Double)? in
            guard let value = nutrient.grams(in: values) else { return nil }
            return (nutrient, value)
        }
        if !known.isEmpty {
            FadioCard(spacing: FadioSpacing.xs) {
                ForEach(known, id: \.0) { entry in
                    HStack {
                        Text(entry.0.name)
                            .foregroundStyle(.fadioInk2)
                        Spacer()
                        Text(verbatim: NutritionText.preciseGrams(entry.1))
                            .monospacedDigit()
                            .foregroundStyle(.fadioInk)
                    }
                    .font(.subheadline)
                    .frame(minHeight: 32)
                    .accessibilityElement(children: .combine)
                }
            }
        }
    }

    @ViewBuilder
    private var actions: some View {
        VStack(spacing: FadioSpacing.xs) {
            if hasChanged {
                Button {
                    Task { await run { await home.setGrams(currentGrams, for: item) } }
                } label: {
                    Text("nutrition.item.save")
                }
                .buttonStyle(.fadioPrimary)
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
