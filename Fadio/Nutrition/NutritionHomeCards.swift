import SwiftUI
import FadioFeatures

// Les cartes de l'onglet Nutrition (maquette `scrNutrition`). Chaque jauge porte sa valeur écrite à côté.

// MARK: - Énergie et macros

struct NutritionEnergyCard: View {
    let energy: DayEnergy?
    /// La somme des repas, si la journée du serveur ne donne pas les macros.
    let totals: NutritionValues

    @Environment(\.dynamicTypeSize) private var typeSize
    @ScaledMetric(relativeTo: .largeTitle) private var ringSize: CGFloat = 112

    var body: some View {
        FadioCard {
            let layout = typeSize.isAccessibilitySize
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: FadioSpacing.m))
                : AnyLayout(HStackLayout(alignment: .center, spacing: FadioSpacing.m))
            layout {
                ring
                VStack(alignment: .leading, spacing: FadioSpacing.xs) {
                    MacroGoalBar(macro: .protein, value: energy?.proteinValue ?? MacroKey.protein.grams(in: totals),
                                 goal: energy?.proteinGoal)
                    MacroGoalBar(macro: .carbs, value: energy?.carbsValue ?? MacroKey.carbs.grams(in: totals),
                                 goal: energy?.carbsGoal)
                    MacroGoalBar(macro: .fat, value: energy?.fatValue ?? MacroKey.fat.grams(in: totals),
                                 goal: energy?.fatGoal)
                }
            }
        }
    }

    private var eaten: Double { energy?.eaten ?? totals.kcal ?? 0 }

    private var remaining: Double? {
        if let remaining = energy?.remaining { return remaining }
        guard let goal = energy?.goal else { return nil }
        return goal - eaten
    }

    private var ring: some View {
        ZStack {
            FadioRing(progress: energy?.fraction ?? 0, color: .fadioViolet, lineWidth: 13)
            VStack(spacing: 0) {
                if let remaining {
                    Text(verbatim: Format.whole(abs(remaining)))
                        .font(.title2.weight(.heavy).monospacedDigit())
                        .foregroundStyle(.fadioInk)
                        .minimumScaleFactor(0.6)
                        .lineLimit(1)
                    Text(remaining >= 0 ? LocalizedStringKey("nutrition.home.remaining") : LocalizedStringKey("nutrition.home.over"))
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.fadioInk2)
                } else {
                    Text(verbatim: Format.whole(eaten))
                        .font(.title2.weight(.heavy).monospacedDigit())
                        .foregroundStyle(.fadioInk)
                    Text("nutrition.home.eaten")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.fadioInk2)
                }
            }
            .padding(FadioSpacing.s)
        }
        .frame(width: ringSize, height: ringSize)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("nutrition.home.energy"))
        .accessibilityValue(Text(verbatim: spokenEnergy))
    }

    private var spokenEnergy: String {
        let eatenText = NutritionText.kcal(eaten)
        guard let goal = energy?.goal else { return eatenText }
        let base = String(localized: "nutrition.home.energy.value \(eatenText) \(NutritionText.kcal(goal))")
        guard let remaining else { return base }
        let rest = remaining >= 0
            ? String(localized: "nutrition.home.energy.left \(NutritionText.kcal(remaining))")
            : String(localized: "nutrition.home.energy.over \(NutritionText.kcal(-remaining))")
        return "\(base), \(rest)"
    }
}

// MARK: - Fibres, sucres, sel

struct NutritionMicroCard: View {
    let rows: [MicroGoalRow]

    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        if !rows.isEmpty {
            FadioCard(padding: FadioSpacing.s) {
                let columns = typeSize.isAccessibilitySize
                    ? [GridItem(.flexible())]
                    : Array(repeating: GridItem(.flexible(), spacing: FadioSpacing.s), count: min(rows.count, 4))
                LazyVGrid(columns: columns, alignment: .leading, spacing: FadioSpacing.s) {
                    ForEach(rows) { row in
                        cell(row)
                    }
                }
            }
        }
    }

    private func cell(_ row: MicroGoalRow) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(row.nutrient.name)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.fadioInk2)
            Text(verbatim: NutritionText.preciseGrams(row.grams))
                .font(.subheadline.weight(.heavy).monospacedDigit())
                .foregroundStyle(row.exceeded ? Color.fadioCoralText : (row.reached ? Color.fadioSuccessText : Color.fadioInk))
            if let goal = row.goal {
                Text(goalLabel(row.nutrient, goal: goal))
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.fadioInk3)
                FadioProgressBar(progress: row.fraction, color: color(row), height: 5)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(row.nutrient.name))
        .accessibilityValue(Text(verbatim: spoken(row)))
    }

    private func goalLabel(_ nutrient: MicroNutrient, goal: Double) -> LocalizedStringKey {
        let text = NutritionText.preciseGrams(goal)
        if nutrient.isLimit { return "nutrition.micro.max \(text)" }
        return "nutrition.micro.min \(text)"
    }

    private func color(_ row: MicroGoalRow) -> Color {
        if row.exceeded { return .fadioCoral }
        if row.reached { return .fadioSuccess }
        return row.nutrient.isLimit ? .fadioInk3 : .fadioSky
    }

    private func spoken(_ row: MicroGoalRow) -> String {
        let value = NutritionText.preciseGrams(row.grams)
        guard let goal = row.goal else { return value }
        let goalText = NutritionText.preciseGrams(goal)
        if row.exceeded { return String(localized: "nutrition.micro.a11y.exceeded \(value) \(goalText)") }
        if row.reached { return String(localized: "nutrition.micro.a11y.reached \(value) \(goalText)") }
        return row.nutrient.isLimit
            ? String(localized: "nutrition.micro.a11y.limit \(value) \(goalText)")
            : String(localized: "nutrition.micro.a11y.target \(value) \(goalText)")
    }
}

// MARK: - Une macro par repas

struct MacroSplitCard: View {
    let split: MacroSplit
    @Binding var macro: MacroKey
    let slots: [MealSlot]

    @Environment(NutritionMemory.self) private var memory
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        FadioCard {
            HStack(alignment: .firstTextBaseline) {
                FadioIconBadge(systemName: "chart.bar.fill", color: macro.kind.fill)
                Text("nutrition.split.title \(macro.spokenName)")
                    .font(.headline)
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: FadioSpacing.xs)
                Text(verbatim: totalText)
                    .font(.footnote.weight(.semibold).monospacedDigit())
                    .foregroundStyle(.fadioInk2)
            }
            Toggle(isOn: perMealBinding) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("nutrition.split.perMeal")
                        .font(.subheadline.weight(.semibold))
                    Text("nutrition.split.perMeal.detail \(Format.whole(MealProteinGoal.defaultTarget))")
                        .font(.caption)
                        .foregroundStyle(.fadioInk2)
                }
            }
            .tint(.fadioViolet)
            .padding(FadioSpacing.s)
            .background(Color.fadioSurface2, in: RoundedRectangle(cornerRadius: FadioRadius.control, style: .continuous))

            Picker("nutrition.split.picker", selection: $macro) {
                ForEach(MacroKey.allCases, id: \.self) { key in
                    Text(key.name).tag(key)
                }
            }
            .pickerStyle(.segmented)
            .onChange(of: macro) { Haptics.selection() }

            VStack(spacing: FadioSpacing.xs) {
                ForEach(split.rows) { row in
                    rowView(row)
                }
            }
            if let remaining = split.remaining, remaining > 0 {
                HStack(alignment: .top, spacing: FadioSpacing.xs) {
                    Image(systemName: "lightbulb.fill")
                        .foregroundStyle(.fadioViolet)
                        .accessibilityHidden(true)
                    if let next = split.nextEmptySlotKey {
                        Text("nutrition.split.tip.slot \(Format.grams(remaining)) \(macro.spokenName.lowercased()) \(NutritionText.slotNameInSentence(next, slots: slots))")
                    } else {
                        Text("nutrition.split.tip \(Format.grams(remaining)) \(macro.spokenName.lowercased())")
                    }
                }
                .font(.footnote.weight(.semibold))
                .foregroundStyle(.fadioInk2)
                .padding(FadioSpacing.s)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.fadioSurface2, in: RoundedRectangle(cornerRadius: FadioRadius.control, style: .continuous))
                .accessibilityElement(children: .combine)
            }
        }
    }

    private var totalText: String {
        guard let goal = split.goal else { return Format.grams(split.eaten) }
        return String(localized: "nutrition.home.valueOfGoal \(NutritionText.wholeGrams(split.eaten)) \(Format.grams(goal))")
    }

    private func rowView(_ row: MacroSplitRow) -> some View {
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4)) : AnyLayout(HStackLayout(spacing: FadioSpacing.xs))
        return layout {
            Text(verbatim: NutritionText.slotName(row.slotKey, slots: slots))
                .font(.subheadline)
                .foregroundStyle(row.isEmpty ? Color.fadioInk3 : Color.fadioInk)
                .lineLimit(typeSize.isAccessibilitySize ? nil : 1)
                .frame(minWidth: typeSize.isAccessibilitySize ? nil : 96, alignment: .leading)
            FadioProgressBar(progress: row.fraction, color: macro.kind.fill)
            Text(verbatim: row.isEmpty ? "—" : Format.grams(row.grams))
                .font(.subheadline.weight(.bold).monospacedDigit())
                .foregroundStyle(row.isEmpty ? Color.fadioInk3 : macro.kind.text)
                .fixedSize()
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: NutritionText.slotName(row.slotKey, slots: slots)))
        .accessibilityValue(row.isEmpty ? Text("nutrition.split.empty") : Text(verbatim: Format.grams(row.grams)))
    }

    private var perMealBinding: Binding<Bool> {
        Binding(get: { memory.perMealProteinGoal }, set: { memory.setPerMealProteinGoal($0); Haptics.selection() })
    }
}

// MARK: - Raccourcis

struct ShortcutItem: Identifiable {
    let id: String
    let title: LocalizedStringKey
    let symbol: String
    let action: () -> Void

    init(id: String, title: LocalizedStringKey, symbol: String, action: @escaping () -> Void) {
        self.id = id
        self.title = title
        self.symbol = symbol
        self.action = action
    }
}

struct ShortcutGrid: View {
    let items: [ShortcutItem]

    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let count = typeSize.isAccessibilitySize ? 1 : (typeSize >= .xxLarge ? 2 : max(items.count, 1))
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: FadioSpacing.xs), count: count), spacing: FadioSpacing.xs) {
            ForEach(items) { item in
                Button(action: item.action) {
                    VStack(spacing: 4) {
                        Image(systemName: item.symbol)
                            .font(.body.weight(.semibold))
                            .foregroundStyle(.fadioViolet)
                            .accessibilityHidden(true)
                        Text(item.title)
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.fadioInk)
                            .multilineTextAlignment(.center)
                    }
                    .frame(maxWidth: .infinity, minHeight: 64)
                    .padding(.vertical, FadioSpacing.xs)
                    .background(Color.fadioSurface, in: RoundedRectangle(cornerRadius: FadioRadius.control, style: .continuous))
                    .fadioShadow(0.7)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
    }
}

// MARK: - Rattrapage d'hier

struct CatchUpCard: View {
    let suggestion: CatchUpSuggestion
    let slots: [MealSlot]
    let add: () async -> Void
    let skip: () -> Void

    @State private var isAdding = false

    var body: some View {
        FadioCard(style: .tinted(.fadioViolet)) {
            HStack(alignment: .top, spacing: FadioSpacing.s) {
                FadioIconBadge(systemName: "clock.arrow.circlepath", color: .fadioViolet, size: 32)
                VStack(alignment: .leading, spacing: 4) {
                    Text("nutrition.catchUp.title \(NutritionText.slotNameInSentence(suggestion.slotKey, slots: slots))")
                        .font(.headline)
                    if let usual = suggestion.usual {
                        Text("nutrition.catchUp.usual \(usual.itemNames.joined(separator: ", ")) \(NutritionText.kcal(usual.kcal))")
                            .font(.subheadline)
                            .foregroundStyle(.fadioInk2)
                    }
                }
                .accessibilityElement(children: .combine)
            }
            ViewThatFits(in: .horizontal) {
                HStack(spacing: FadioSpacing.xs) { buttons }
                VStack(alignment: .leading, spacing: FadioSpacing.xs) { buttons }
            }
        }
    }

    @ViewBuilder
    private var buttons: some View {
        Button {
            Task {
                isAdding = true
                await add()
                isAdding = false
            }
        } label: {
            Text(suggestion.usual == nil ? LocalizedStringKey("nutrition.catchUp.log") : LocalizedStringKey("nutrition.catchUp.add"))
        }
        .buttonStyle(.fadioSecondary)
        .disabled(isAdding)
        Button("nutrition.catchUp.skip", action: skip)
            .buttonStyle(FadioSecondaryButtonStyle(color: .fadioInk3, textColor: .fadioInk2))
    }
}

// MARK: - En un geste

struct HabitsRow: View {
    let habits: [ReadyItem]
    let add: (ReadyItem) async -> Void

    var body: some View {
        if !habits.isEmpty {
            VStack(alignment: .leading, spacing: FadioSpacing.xs) {
                FadioSectionHeader("nutrition.habits.title") {
                    Text("nutrition.habits.subtitle")
                        .foregroundStyle(.fadioInk3)
                }
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: FadioSpacing.xs) {
                        ForEach(Array(habits.prefix(8).enumerated()), id: \.offset) { entry in
                            chip(entry.element)
                        }
                    }
                    .padding(.vertical, 4)
                }
            }
        }
    }

    private func chip(_ item: ReadyItem) -> some View {
        Button {
            Task { await add(item) }
        } label: {
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: item.name)
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(.fadioInk)
                    .lineLimit(1)
                if let kcal = item.nutrition.kcal {
                    Text(verbatim: NutritionText.kcal(kcal))
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.fadioInk2)
                }
            }
            .padding(.horizontal, FadioSpacing.s)
            .frame(minHeight: 52)
            .background(Color.fadioSurface, in: RoundedRectangle(cornerRadius: FadioRadius.control, style: .continuous))
            .fadioShadow(0.7)
        }
        .buttonStyle(.plain)
        .accessibilityHint(Text("nutrition.habits.hint"))
    }
}

// MARK: - Carte repas

struct MealCard<Extra: View>: View {
    let section: MealSection
    let slots: [MealSlot]
    let timeZone: TimeZone
    let showsProteinGoal: Bool
    /// Pour un repas vide : ce qui reste de la journée (« 910 kcal dispo »).
    let availableKcal: Double?
    let onAdd: () -> Void
    let onSelect: (JournalItem) -> Void
    let onEdit: () -> Void
    let onSaveFavorite: () -> Void
    let extra: Extra

    @Environment(\.dynamicTypeSize) private var typeSize

    init(section: MealSection, slots: [MealSlot], timeZone: TimeZone, showsProteinGoal: Bool, availableKcal: Double?,
         onAdd: @escaping () -> Void, onSelect: @escaping (JournalItem) -> Void, onEdit: @escaping () -> Void,
         onSaveFavorite: @escaping () -> Void, @ViewBuilder extra: () -> Extra) {
        self.section = section
        self.slots = slots
        self.timeZone = timeZone
        self.showsProteinGoal = showsProteinGoal
        self.availableKcal = availableKcal
        self.onAdd = onAdd
        self.onSelect = onSelect
        self.onEdit = onEdit
        self.onSaveFavorite = onSaveFavorite
        self.extra = extra()
    }

    private var name: String { NutritionText.slotName(section.slotKey, slots: slots) }

    var body: some View {
        FadioCard(spacing: FadioSpacing.xs) {
            header
            if !section.isEmpty {
                macros
                VStack(spacing: 0) {
                    ForEach(section.items) { item in
                        itemRow(item)
                        if item.id != section.items.last?.id {
                            Divider().overlay(Color.fadioLine)
                        }
                    }
                }
            }
            extra
        }
    }

    private var header: some View {
        HStack(alignment: .center, spacing: FadioSpacing.s) {
            HStack(alignment: .center, spacing: FadioSpacing.s) {
                FadioIconBadge(systemName: "fork.knife", color: .fadioCoral, size: 32)
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: name)
                        .font(.headline)
                        .foregroundStyle(.fadioInk)
                    Text(verbatim: subtitle)
                        .font(.caption)
                        .foregroundStyle(.fadioInk2)
                }
                Spacer(minLength: 4)
                if showsProteinGoal, !section.isEmpty {
                    proteinBadge
                }
                Text(verbatim: kcalText)
                    .font(.subheadline.weight(.bold).monospacedDigit())
                    .foregroundStyle(section.isEmpty ? Color.fadioInk3 : Color.fadioInk)
            }
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)
            Menu {
                Button(action: onAdd) {
                    Label("nutrition.meal.add", systemImage: "plus")
                }
                if !section.isEmpty {
                    Button(action: onEdit) {
                        Label("nutrition.meal.edit", systemImage: "pencil")
                    }
                    Button(action: onSaveFavorite) {
                        Label("nutrition.meal.saveFavorite", systemImage: "heart")
                    }
                }
            } label: {
                Image(systemName: "plus")
                    .font(.body.weight(.bold))
                    .foregroundStyle(.fadioVioletText)
                    .frame(width: 44, height: 44)
                    .background(Color.fadioViolet.opacity(0.14), in: Circle())
            } primaryAction: {
                onAdd()
            }
            .accessibilityLabel(Text("nutrition.meal.add.a11y \(NutritionText.slotNameInSentence(section.slotKey, slots: slots))"))
            .accessibilityHint(Text("nutrition.meal.add.hint"))
        }
    }

    private var subtitle: String {
        if section.isEmpty { return String(localized: "nutrition.meal.empty") }
        let count = String(localized: "nutrition.meal.items \(section.items.count)")
        if let time = NutritionText.time(of: section.timestamp, timeZone: timeZone) { return "\(time) · \(count)" }
        return count
    }

    private var kcalText: String {
        if section.isEmpty, let availableKcal, availableKcal > 0 {
            return String(localized: "nutrition.meal.available \(NutritionText.kcal(availableKcal))")
        }
        return NutritionText.kcal(section.kcal)
    }

    private var proteinBadge: some View {
        let reached = MealProteinGoal.isReached(section)
        return HStack(spacing: 2) {
            if reached {
                Image(systemName: "checkmark")
                    .font(.caption2.weight(.heavy))
                    .accessibilityHidden(true)
            }
            Text("nutrition.meal.proteinGoal \(NutritionText.wholeGrams(section.grams(.protein))) \(Format.whole(MealProteinGoal.defaultTarget))")
        }
        .font(.caption.weight(.bold).monospacedDigit())
        .foregroundStyle(reached ? Color.fadioSuccessText : Color.fadioCoralText)
        .padding(.horizontal, 8)
        .padding(.vertical, 3)
        .background((reached ? Color.fadioSuccess : Color.fadioCoral).opacity(0.14), in: Capsule())
    }

    private var macros: some View {
        VStack(alignment: .leading, spacing: 6) {
            FadioMacroStack(protein: section.grams(.protein), carbs: section.grams(.carbs), fat: section.grams(.fat), height: 8)
            let layout = typeSize.isAccessibilitySize
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: 2)) : AnyLayout(HStackLayout(spacing: FadioSpacing.s))
            layout {
                ForEach(MacroKey.allCases, id: \.self) { macro in
                    HStack(spacing: 4) {
                        MacroDot(macro: macro)
                        Text(verbatim: Format.grams(section.grams(macro)))
                            .font(.caption.weight(.bold).monospacedDigit())
                            .foregroundStyle(macro.kind.text)
                        Text(macro.name)
                            .font(.caption)
                            .foregroundStyle(.fadioInk2)
                    }
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("nutrition.meal.macros.a11y"))
        .accessibilityValue(Text(verbatim: NutritionText.spokenMacros(section.totals)))
    }

    private func itemRow(_ item: JournalItem) -> some View {
        Button {
            onSelect(item)
        } label: {
            HStack(alignment: .center, spacing: FadioSpacing.s) {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 4) {
                        Text(verbatim: item.item.name ?? String(localized: "nutrition.edit.unnamed"))
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.fadioInk)
                        if let grams = item.item.grams {
                            Text(verbatim: "· \(Format.grams(grams))")
                                .font(.subheadline)
                                .foregroundStyle(.fadioInk2)
                        }
                    }
                    ItemMacrosLine(values: item.nutrition)
                }
                Spacer(minLength: FadioSpacing.xs)
                if let kcal = item.item.kcal {
                    Text(verbatim: NutritionText.kcal(kcal))
                        .font(.subheadline.monospacedDigit())
                        .foregroundStyle(.fadioInk2)
                }
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(.fadioInk3)
                    .accessibilityHidden(true)
            }
            .frame(minHeight: 52)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: spoken(item)))
        .accessibilityHint(Text("nutrition.meal.item.hint"))
        .accessibilityAddTraits(.isButton)
    }

    private func spoken(_ item: JournalItem) -> String {
        var parts = [item.item.name ?? String(localized: "nutrition.edit.unnamed")]
        if let grams = item.item.grams { parts.append(Format.grams(grams)) }
        if let kcal = item.item.kcal { parts.append(NutritionText.kcal(kcal)) }
        parts.append(NutritionText.spokenMacros(item.nutrition))
        return parts.joined(separator: ", ")
    }
}

extension MealCard where Extra == EmptyView {
    init(section: MealSection, slots: [MealSlot], timeZone: TimeZone, showsProteinGoal: Bool, availableKcal: Double?,
         onAdd: @escaping () -> Void, onSelect: @escaping (JournalItem) -> Void, onEdit: @escaping () -> Void,
         onSaveFavorite: @escaping () -> Void) {
        self.init(section: section, slots: slots, timeZone: timeZone, showsProteinGoal: showsProteinGoal, availableKcal: availableKcal,
                  onAdd: onAdd, onSelect: onSelect, onEdit: onEdit, onSaveFavorite: onSaveFavorite) { EmptyView() }
    }
}

/// La forme d'une carte repas pendant le chargement.
struct MealCardPlaceholder: View {
    var body: some View {
        FadioCard {
            HStack {
                FadioIconBadge(systemName: "fork.knife", color: .fadioCoral, size: 32)
                Text(verbatim: NutritionText.slotName("breakfast"))
                    .font(.headline)
                Spacer()
                Text(verbatim: NutritionText.kcal(420))
            }
            FadioMacroStack(protein: 25, carbs: 65, fat: 4, height: 8)
            Text(verbatim: String(repeating: " ", count: 24))
        }
        .fadioSkeleton(true)
        .accessibilityHidden(true)
    }
}

// MARK: - Pour boucler ta journée

struct ClosingCard: View {
    let suggestions: [ClosingSuggestion]
    let remainingKcal: Double?
    let remainingProtein: Double?
    let add: (MealIdea) async -> Void

    @Environment(\.fadioContext) private var context
    @State private var adding: String?

    var body: some View {
        VStack(alignment: .leading, spacing: FadioSpacing.xs) {
            HStack(spacing: FadioSpacing.xs) {
                MascotView(pose: .apple, size: 40)
                Text("nutrition.closing.title")
                    .font(.subheadline.weight(.heavy))
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: 4)
                if let remainingKcal {
                    Text(verbatim: leftText(remainingKcal))
                        .font(.caption.weight(.semibold).monospacedDigit())
                        .foregroundStyle(.fadioInk2)
                }
            }
            ForEach(suggestions) { suggestion in
                row(suggestion)
            }
        }
        .padding(FadioSpacing.s)
        .background(Color.fadioSurface2, in: RoundedRectangle(cornerRadius: FadioRadius.control, style: .continuous))
    }

    private func leftText(_ kcal: Double) -> String {
        if let remainingProtein, remainingProtein > 0 {
            return String(localized: "nutrition.closing.leftProtein \(NutritionText.kcal(kcal)) \(Format.grams(remainingProtein))")
        }
        return String(localized: "nutrition.closing.left \(NutritionText.kcal(kcal))")
    }

    private func row(_ suggestion: ClosingSuggestion) -> some View {
        let idea = suggestion.idea
        return ViewThatFits(in: .horizontal) {
            HStack(alignment: .center, spacing: FadioSpacing.s) {
                details(suggestion)
                Spacer(minLength: 4)
                addButton(idea)
            }
            VStack(alignment: .leading, spacing: FadioSpacing.xs) {
                details(suggestion)
                addButton(idea)
            }
        }
        .padding(.vertical, 4)
    }

    private func details(_ suggestion: ClosingSuggestion) -> some View {
        let idea = suggestion.idea
        return VStack(alignment: .leading, spacing: 2) {
            Text("nutrition.closing.row \(title(idea)) \(NutritionText.kcal(idea.kcal))")
                .font(.subheadline.weight(.bold))
            Text(verbatim: idea.itemNames.joined(separator: ", "))
                .font(.caption)
                .foregroundStyle(.fadioInk2)
                .lineLimit(2)
            HStack(spacing: 6) {
                ItemMacrosLine(values: idea.totals)
                Text(verbatim: "·")
                    .foregroundStyle(.fadioInk3)
                    .accessibilityHidden(true)
                Text(fit(suggestion.fit))
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.fadioInk2)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private func addButton(_ idea: MealIdea) -> some View {
        Button {
            Task {
                adding = idea.id
                await add(idea)
                adding = nil
            }
        } label: {
            Text("nutrition.closing.add")
        }
        .buttonStyle(.fadioSecondary)
        .disabled(adding != nil)
        .accessibilityLabel(Text("nutrition.closing.add.a11y \(title(idea))"))
    }

    private func title(_ idea: MealIdea) -> String {
        switch idea.origin {
        case let .pastMeal(day, _):
            let weekday = context.startOfDay(day).formatted(.dateTime.weekday(.wide))
            return String(localized: "nutrition.closing.like \(weekday)")
        case .favorite, .recipe:
            return idea.name
        }
    }

    private func fit(_ fit: IdeaFit) -> LocalizedStringKey {
        switch fit {
        case .matchesRemaining: return "nutrition.closing.fit.matches"
        case .finishesProtein: return "nutrition.closing.fit.protein"
        case .light: return "nutrition.closing.fit.light"
        }
    }
}

// MARK: - Hydratation et boissons

struct HydrationCard: View {
    let liters: Double
    let goal: Double?
    let add: (Double) async -> Void
    let drink: (QuickDrink) async -> Void

    @Environment(\.dynamicTypeSize) private var typeSize

    init(liters: Double, goal: Double?, add: @escaping (Double) async -> Void, drink: @escaping (QuickDrink) async -> Void) {
        self.liters = liters
        self.goal = goal
        self.add = add
        self.drink = drink
    }

    var body: some View {
        VStack(alignment: .leading, spacing: FadioSpacing.xs) {
            FadioSectionHeader("nutrition.hydration.title") {
                Text(verbatim: amountText)
                    .monospacedDigit()
                    .foregroundStyle(.fadioSkyText)
            }
            FadioCard {
                FadioProgressBar(progress: (goal ?? 0) > 0 ? liters / (goal ?? 1) : 0, color: .fadioSky, height: 10)
                    .accessibilityHidden(true)
                HStack(spacing: FadioSpacing.xs) {
                    waterButton(0.25, label: "nutrition.hydration.add250")
                    waterButton(0.5, label: "nutrition.hydration.add500")
                }
                LazyVGrid(columns: [GridItem(.adaptive(minimum: typeSize.isAccessibilitySize ? 220 : 100), spacing: FadioSpacing.xs)],
                          spacing: FadioSpacing.xs) {
                    ForEach(QuickDrink.allCases, id: \.self) { item in
                        drinkButton(item)
                    }
                }
                Text("nutrition.hydration.footer")
                    .font(.caption)
                    .foregroundStyle(.fadioInk2)
            }
        }
    }

    private var amountText: String {
        if let goal, goal > 0 {
            return String(localized: "nutrition.hydration.amount \(Format.liters(liters)) \(Format.liters(goal))")
        }
        return Format.liters(liters)
    }

    private func waterButton(_ amount: Double, label: LocalizedStringKey) -> some View {
        Button {
            Task { await add(amount) }
        } label: {
            Label(label, systemImage: "drop.fill")
        }
        .buttonStyle(FadioSecondaryButtonStyle(color: .fadioSky, textColor: .fadioSkyText, expands: true))
        .accessibilityValue(Text(verbatim: amountText))
    }

    private func waterLabel(_ item: QuickDrink) -> LocalizedStringKey {
        guard item.waterLiters > 0 else { return "nutrition.drink.noWater" }
        return "nutrition.drink.water \(Format.whole(item.waterLiters * 1000))"
    }

    private func drinkButton(_ item: QuickDrink) -> some View {
        Button {
            Task { await drink(item) }
        } label: {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 4) {
                    Image(systemName: item.symbolName)
                        .foregroundStyle(item.waterLiters > 0 ? Color.fadioSky : Color.fadioViolet)
                        .accessibilityHidden(true)
                    Text(verbatim: item.name)
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(.fadioInk)
                        .lineLimit(2)
                }
                Text("nutrition.drink.detail \(Format.whole(item.centiliters)) \(NutritionText.kcal(item.kcal))")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.fadioInk2)
                Text(waterLabel(item))
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(item.waterLiters > 0 ? Color.fadioSkyText : Color.fadioInk3)
            }
            .frame(maxWidth: .infinity, minHeight: 64, alignment: .leading)
            .padding(FadioSpacing.xs)
            .background(Color.fadioSurface2, in: RoundedRectangle(cornerRadius: FadioRadius.control, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityHint(Text("nutrition.drink.hint"))
    }
}

// MARK: - La semaine en macros

struct WeekMacrosCard: View {
    let week: WeekMacros
    let slots: [MealSlot]

    @Environment(\.fadioContext) private var context
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        VStack(alignment: .leading, spacing: FadioSpacing.xs) {
            FadioSectionHeader("nutrition.week.title") {
                if week.countedDays > 0 {
                    Text("nutrition.week.count \(week.reachedCount) \(week.countedDays)")
                        .foregroundStyle(.fadioInk3)
                }
            }
            FadioCard {
                HStack(spacing: FadioSpacing.xs) {
                    FadioIconBadge(systemName: "target", color: .fadioCoral)
                    Text("nutrition.week.reached")
                        .font(.subheadline.weight(.bold))
                }
                let columns = Array(repeating: GridItem(.flexible(), spacing: 4), count: typeSize.isAccessibilitySize ? 4 : 7)
                LazyVGrid(columns: columns, spacing: FadioSpacing.xs) {
                    ForEach(week.days) { day in
                        dayDot(day)
                    }
                }
                if !week.averages.isEmpty {
                    HStack(spacing: FadioSpacing.xs) {
                        FadioIconBadge(systemName: "fork.knife", color: .fadioCoral)
                        Text("nutrition.week.average")
                            .font(.subheadline.weight(.bold))
                    }
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: typeSize.isAccessibilitySize ? 200 : 72), spacing: FadioSpacing.xs)],
                              spacing: FadioSpacing.xs) {
                        ForEach(week.averages) { average in
                            VStack(spacing: 2) {
                                Text(verbatim: Format.grams(average.average))
                                    .font(.subheadline.weight(.heavy).monospacedDigit())
                                    .foregroundStyle(average.isLow ? Color.fadioCoralText : Color.fadioInk)
                                Text(verbatim: NutritionText.slotName(average.slotKey, slots: slots))
                                    .font(.caption2)
                                    .foregroundStyle(.fadioInk2)
                                    .lineLimit(2)
                                    .multilineTextAlignment(.center)
                            }
                            .frame(maxWidth: .infinity, minHeight: 44)
                            .padding(4)
                            .background(Color.fadioSurface2, in: RoundedRectangle(cornerRadius: FadioRadius.control, style: .continuous))
                            .accessibilityElement(children: .combine)
                        }
                    }
                }
                if let weakest = week.weakestSlotKey, let average = week.averages.first(where: { $0.slotKey == weakest }) {
                    HStack(alignment: .top, spacing: FadioSpacing.xs) {
                        Image(systemName: "lightbulb.fill")
                            .foregroundStyle(.fadioViolet)
                            .accessibilityHidden(true)
                        Text("nutrition.week.tip \(NutritionText.slotNameInSentence(weakest, slots: slots)) \(Format.grams(average.average)) \(Format.grams(MealProteinGoal.defaultTarget))")
                    }
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.fadioInk2)
                    .padding(FadioSpacing.s)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color.fadioSurface2, in: RoundedRectangle(cornerRadius: FadioRadius.control, style: .continuous))
                    .accessibilityElement(children: .combine)
                }
            }
        }
    }

    private func dayDot(_ day: WeekDayMacro) -> some View {
        let date = context.startOfDay(day.day)
        return VStack(spacing: 4) {
            ZStack {
                Circle().fill(background(day.status))
                Image(systemName: symbol(day.status))
                    .font(.caption.weight(.heavy))
                    .foregroundStyle(foreground(day.status))
            }
            .frame(width: 32, height: 32)
            Text(date, format: .dateTime.weekday(.narrow))
                .font(.caption2.weight(.semibold))
                .foregroundStyle(.fadioInk2)
        }
        .frame(minHeight: 44)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(date, format: .dateTime.weekday(.wide)))
        .accessibilityValue(Text(status(day)))
    }

    private func symbol(_ status: DayGoalStatus) -> String {
        switch status {
        case .reached: return "checkmark"
        case .missed: return "minus"
        case .inProgress: return "ellipsis"
        case .logged: return "circle.fill"
        case .noData: return "circle.dotted"
        }
    }

    private func background(_ status: DayGoalStatus) -> Color {
        switch status {
        case .reached: return Color.fadioSuccess.opacity(0.2)
        case .missed: return Color.fadioCoral.opacity(0.14)
        case .inProgress, .logged, .noData: return Color.fadioSurface2
        }
    }

    private func foreground(_ status: DayGoalStatus) -> Color {
        switch status {
        case .reached: return .fadioSuccessText
        case .missed: return .fadioCoralText
        case .inProgress, .logged: return .fadioInk2
        case .noData: return .fadioInk3
        }
    }

    private func status(_ day: WeekDayMacro) -> LocalizedStringKey {
        switch day.status {
        case .reached: return "nutrition.week.status.reached \(Format.grams(day.protein ?? 0))"
        case .missed: return "nutrition.week.status.missed \(Format.grams(day.protein ?? 0))"
        case .inProgress: return "nutrition.week.status.inProgress"
        case .logged: return "nutrition.week.status.logged \(Format.grams(day.protein ?? 0))"
        case .noData: return "nutrition.week.status.noData"
        }
    }
}
