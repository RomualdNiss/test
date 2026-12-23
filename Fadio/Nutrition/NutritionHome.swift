import SwiftUI
import UIKit
import FadioFeatures

/// Onglet Nutrition : le journal du jour par repas (maquette `scrNutrition`).
/// En-tête énergie et macros, objectifs secondaires, protéines par repas, raccourcis, rattrapage d'hier,
/// habitudes en un geste, cartes repas (macros par repas et par aliment), « Pour boucler ta journée »,
/// hydratation et boissons, semaine en macros. Les données du jour viennent de `TodayModel` (journée et repas).
struct NutritionScreen: View {
    @Environment(TodayModel.self) private var today
    @Environment(NutritionHomeModel.self) private var home
    @Environment(NutritionMemory.self) private var memory
    @Environment(AppModel.self) private var app
    @Environment(AppRouter.self) private var router
    @Environment(FadioBarModel.self) private var bar
    @Environment(\.fadioContext) private var context
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var macro: MacroKey = .protein
    @State private var selectedItem: JournalItem?
    @State private var favoriteSection: MealSection?
    @State private var favoriteName = ""
    @State private var toastID = 0

    private var sections: [MealSection] {
        NutritionJournal.sections(meals: today.meals.value ?? [], slotKeys: today.mealSlotKeys, day: today.day)
    }

    var body: some View {
        let sections = self.sections
        ScrollView {
            VStack(alignment: .leading, spacing: FadioSpacing.s) {
                if today.summary.value == nil, today.meals.value == nil, let error = today.summary.error ?? today.meals.error {
                    ErrorStateView(message: error.userMessage) { await reload() }
                        .frame(minHeight: 280)
                } else {
                    if today.summary.isStale || today.meals.isStale {
                        OfflineBanner(pendingCount: 0)
                            .frame(maxWidth: .infinity)
                    }
                    NutritionEnergyCard(energy: today.ring, totals: NutritionJournal.total(of: sections))
                        .fadioSkeleton(today.summary.value == nil && today.summary.isLoading)
                    NutritionMicroCard(rows: MicroGoalRow.build(totals: NutritionJournal.total(of: sections), goals: home.microGoals))
                    MacroSplitCard(split: MacroSplit.build(sections: sections, macro: macro, goal: goal(for: macro)),
                                   macro: $macro, slots: today.mealSlots)
                    shortcuts
                    if let catchUp = home.catchUp(day: today.day, slotKeys: today.mealSlotKeys, dismissed: memory.dismissedCatchUps) {
                        CatchUpCard(suggestion: catchUp, slots: today.mealSlots) {
                            await addCatchUp(catchUp)
                        } skip: {
                            memory.dismissCatchUp(day: catchUp.day, slotKey: catchUp.slotKey)
                        }
                    }
                    HabitsRow(habits: home.habits) { item in
                        _ = await add([item], slot: currentSlot)
                    }
                    FadioSectionHeader("nutrition.home.meals")
                    mealCards(sections)
                    HydrationCard(liters: today.waterLiters, goal: today.hydrationGoal) { liters in
                        await logWater(liters)
                    } drink: { drink in
                        await logDrink(drink)
                    }
                    WeekMacrosCard(week: home.week(day: today.day, dayMeals: today.meals.value ?? [],
                                                   proteinGoal: today.ring?.proteinGoal, slotKeys: today.mealSlotKeys),
                                   slots: today.mealSlots)
                }
            }
            .padding(.horizontal, FadioSpacing.m)
            .padding(.bottom, FadioSpacing.xxl)
        }
        .background(Color.fadioBackground.ignoresSafeArea())
        .navigationTitle(Text("tab.nutrition"))
        .toolbar { toolbar }
        .overlay(alignment: .bottom) { toast }
        .task(id: app.syncGeneration) { await reload() }
        .task(id: today.day) { await home.load(day: today.day) }
        .refreshable { await reload() }
        .sheet(item: $selectedItem) { item in
            MealItemDetailView(item: item, day: today.day, dayMeals: today.meals.value ?? [], slots: today.mealSlots,
                               goals: today.ring)
        }
        .alert("nutrition.favorite.save.title", isPresented: favoriteAlertBinding) {
            TextField("nutrition.favorite.save.name", text: $favoriteName)
            Button("action.cancel", role: .cancel) { favoriteSection = nil }
            Button("nutrition.favorite.save.action") {
                if let section = favoriteSection {
                    let name = favoriteName
                    Task {
                        if await home.saveFavorite(section, name: name, slotLabel: NutritionText.slotName(section.slotKey, slots: today.mealSlots)) {
                            Haptics.success()
                        }
                    }
                }
                favoriteSection = nil
            }
        } message: {
            Text("nutrition.favorite.save.message")
        }
        .alert("nutrition.error.title", isPresented: writeErrorBinding) {
            Button("action.ok") { home.writeError = nil }
        } message: {
            Text(verbatim: home.writeError?.userMessage ?? "")
        }
        .onChange(of: home.feedback) { _, newValue in
            guard newValue != nil else { return }
            toastID += 1
            let shown = toastID
            Task {
                try? await Task.sleep(for: .seconds(2.5))
                if toastID == shown {
                    withAnimation(reduceMotion ? nil : FadioMotion.snappy) { home.feedback = nil }
                }
            }
        }
    }

    // MARK: Parties

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        ToolbarItemGroup(placement: .primaryAction) {
            Button {
                router.present(.nutrition(.fasting))
            } label: {
                Image(systemName: fastingSymbol)
            }
            .accessibilityLabel(Text("nutrition.fasting.title"))
            Button {
                router.present(.nutrition(.shoppingList))
            } label: {
                Image(systemName: "checklist")
            }
            .accessibilityLabel(Text("nutrition.shopping.title"))
            Button {
                router.present(.nutrition(.recipes))
            } label: {
                Image(systemName: "book")
            }
            .accessibilityLabel(Text("nutrition.home.recipes"))
        }
    }

    private var shortcuts: some View {
        ShortcutGrid(items: [
            ShortcutItem(id: "barcode", title: "nutrition.home.scan", symbol: "barcode.viewfinder") {
                router.present(.nutrition(.camera(day: today.day, slotKey: currentSlot, mode: .barcode)))
            },
            ShortcutItem(id: "photo", title: "actions.photo", symbol: "camera.fill") {
                router.present(.nutrition(.camera(day: today.day, slotKey: currentSlot, mode: .plate)))
            },
            ShortcutItem(id: "search", title: "nutrition.home.search", symbol: "magnifyingglass") {
                router.present(.nutrition(.logMeal(day: today.day, slotKey: nil, query: nil)))
            },
            ShortcutItem(id: "myFoods", title: "nutrition.home.myFoods", symbol: "leaf.fill") {
                router.present(.nutrition(.myFoods))
            },
        ])
    }

    @ViewBuilder
    private func mealCards(_ sections: [MealSection]) -> some View {
        let split = MacroSplit.build(sections: sections, macro: .protein, goal: today.ring?.proteinGoal)
        let closingSlot: String? = today.isToday ? (split.nextEmptySlotKey ?? sections.last(where: \.isEmpty)?.slotKey) : nil
        if today.meals.value == nil, today.meals.isLoading {
            ForEach(0..<3, id: \.self) { _ in
                MealCardPlaceholder()
            }
        } else {
            ForEach(sections) { section in
                MealCard(
                    section: section,
                    slots: today.mealSlots,
                    timeZone: context.timeZone(),
                    showsProteinGoal: memory.perMealProteinGoal,
                    availableKcal: section.isEmpty ? today.ring?.remaining : nil,
                    onAdd: { router.present(.nutrition(.logMeal(day: today.day, slotKey: section.slotKey, query: nil))) },
                    onSelect: { item in selectedItem = item },
                    onEdit: {
                        if let id = section.primaryMealID {
                            router.present(.nutrition(.editMeal(day: today.day, mealId: id)))
                        }
                    },
                    onSaveFavorite: {
                        favoriteName = NutritionText.slotName(section.slotKey, slots: today.mealSlots)
                        favoriteSection = section
                    }
                ) {
                    if section.slotKey == closingSlot {
                        closingSuggestions(for: section.slotKey)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func closingSuggestions(for slotKey: String) -> some View {
        let remainingProtein = today.ring.flatMap { ring -> Double? in
            guard let goal = ring.proteinGoal else { return nil }
            return goal - (ring.proteinValue ?? 0)
        }
        let suggestions = DayClosing.suggest(remainingKcal: today.ring?.remaining, remainingProtein: remainingProtein,
                                             ideas: home.ideas)
        if !suggestions.isEmpty {
            ClosingCard(suggestions: suggestions, remainingKcal: today.ring?.remaining, remainingProtein: remainingProtein) { idea in
                _ = await add(idea.items, slot: slotKey)
            }
        }
    }

    @ViewBuilder
    private var toast: some View {
        if let feedback = home.feedback {
            NutritionToast(message: feedback.message)
                .padding(.bottom, FadioSpacing.m)
                .transition(reduceMotion ? AnyTransition.opacity : AnyTransition.move(edge: .bottom).combined(with: .opacity))
                .onAppear {
                    UIAccessibility.post(notification: .announcement, argument: feedback.message)
                }
        } else {
            TodayUndoToast()
        }
    }

    // MARK: Gestes

    /// Le moment du repas en cours (deviné à l'heure, sur les moments de l'utilisateur).
    private var currentSlot: String {
        MealSlots.guess(hour: today.isToday ? context.hour : 12, slots: today.mealSlots)
    }

    private func goal(for macro: MacroKey) -> Double? {
        switch macro {
        case .protein: return today.ring?.proteinGoal
        case .carbs: return today.ring?.carbsGoal
        case .fat: return today.ring?.fatGoal
        }
    }

    private func reload() async {
        await today.load()
        await home.load(day: today.day)
    }

    @discardableResult
    private func add(_ items: [ReadyItem], slot: String) async -> Bool {
        let ok = await home.add(items, to: slot, day: today.day, dayMeals: today.meals.value ?? [])
        if ok { Haptics.success() }
        return ok
    }

    private func addCatchUp(_ catchUp: CatchUpSuggestion) async {
        guard let usual = catchUp.usual else {
            router.present(.nutrition(.logMeal(day: catchUp.day, slotKey: catchUp.slotKey, query: nil)))
            return
        }
        // Le repas part sur hier : `dayMeals` vide (le moment manque justement ce jour-là).
        if await home.add(usual, to: catchUp.slotKey, day: catchUp.day, dayMeals: []) {
            Haptics.success()
            memory.dismissCatchUp(day: catchUp.day, slotKey: catchUp.slotKey)
        }
    }

    private func logWater(_ liters: Double) async {
        let goal = today.hydrationGoal ?? 0
        let before = today.waterLiters
        if today.isToday {
            bar.addWater(liters: liters)
            if goal > 0, before < goal, today.waterLiters >= goal { Haptics.success() } else { Haptics.tap() }
        } else if await today.logWater(liters: liters, on: today.day) {
            if goal > 0, before < goal, today.waterLiters >= goal { Haptics.success() } else { Haptics.tap() }
        }
    }

    private func logDrink(_ drink: QuickDrink) async {
        var ok = true
        if drink.waterLiters > 0 {
            ok = await today.logWater(liters: drink.waterLiters, on: today.day)
        }
        if let item = drink.mealItem(name: drink.name) {
            ok = await home.add([item], to: currentSlot, day: today.day, dayMeals: today.meals.value ?? []) && ok
        } else if ok {
            home.feedback = .added(name: drink.name, kcal: nil)
        }
        if ok { Haptics.tap() }
    }

    private var fastingSymbol: String {
        if memory.fasting == nil { return "moon" }
        return "moon.fill"
    }

    private var favoriteAlertBinding: Binding<Bool> {
        Binding(get: { favoriteSection != nil }, set: { if !$0 { favoriteSection = nil } })
    }

    private var writeErrorBinding: Binding<Bool> {
        Binding(get: { home.writeError != nil }, set: { if !$0 { home.writeError = nil } })
    }
}
