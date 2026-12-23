import SwiftUI
import FadioFeatures

/// Le « + » d'un repas (maquette `addMealHTML`) : les raccourcis (chercher, scanner, photo),
/// puis Favoris (repas enregistrés, habitudes, recettes), Hier et Autre jour (copier un repas entier).
struct AddToMealView: View {
    let day: DayKey
    let slotKey: String

    @Environment(NutritionHomeModel.self) private var home
    @Environment(TodayModel.self) private var today
    @Environment(AppRouter.self) private var router
    @Environment(\.fadioContext) private var context
    @Environment(\.dismiss) private var dismiss
    enum Source: String, CaseIterable, Hashable {
        case favorites, yesterday, otherDay
    }

    @State private var source: Source = .favorites
    @State private var otherDay: DayKey?
    @State private var busy = false
    @State private var favoriteToDelete: MealTemplate?

    private var slotName: String { NutritionText.slotName(slotKey, slots: today.mealSlots) }
    private var yesterday: DayKey { day.adding(days: -1) }

    /// Les repas du jour visé, pour retrouver le repas du moment (ou celui créé hors ligne).
    private var dayMeals: [Meal] {
        if day == today.day { return today.meals.value ?? [] }
        return home.meals(on: day).value ?? []
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    shortcuts
                        .listRowInsets(EdgeInsets())
                        .listRowBackground(Color.clear)
                }
                Section {
                    Picker("nutrition.add.source", selection: $source) {
                        Text("nutrition.add.favorites").tag(Source.favorites)
                        Text("nutrition.add.yesterday").tag(Source.yesterday)
                        Text("nutrition.add.otherDay").tag(Source.otherDay)
                    }
                    .pickerStyle(.segmented)
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(Color.clear)
                }
                switch source {
                case .favorites:
                    favoritesSections
                case .yesterday:
                    mealsSection(on: yesterday)
                case .otherDay:
                    Section {
                        dayStrip
                            .listRowInsets(EdgeInsets())
                            .listRowBackground(Color.clear)
                    }
                    if let otherDay {
                        mealsSection(on: otherDay)
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(Color.fadioBackground.ignoresSafeArea())
            .navigationTitle(Text("nutrition.add.title \(slotName)"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("action.cancel") { dismiss() }
                }
            }
            .disabled(busy)
            .task { await home.load(day: today.day) }
            .task(id: loadKey) { await loadSelectedDay() }
            .confirmationDialog("nutrition.favorite.delete.title", isPresented: deleteBinding, titleVisibility: .visible,
                                presenting: favoriteToDelete) { template in
                Button("nutrition.favorite.delete.action", role: .destructive) {
                    Task { await home.deleteFavorite(template) }
                }
            } message: { template in
                Text("nutrition.favorite.delete.message \(template.name)")
            }
        }
    }

    // MARK: Raccourcis

    private var shortcuts: some View {
        ShortcutGrid(items: [
            ShortcutItem(id: "search", title: "nutrition.home.search", symbol: "magnifyingglass") {
                router.present(.nutrition(.logMeal(day: day, slotKey: slotKey, query: nil)))
            },
            ShortcutItem(id: "barcode", title: "nutrition.home.scan", symbol: "barcode.viewfinder") {
                router.present(.nutrition(.camera(day: day, slotKey: slotKey, mode: .barcode)))
            },
            ShortcutItem(id: "photo", title: "actions.photo", symbol: "camera.fill") {
                router.present(.nutrition(.camera(day: day, slotKey: slotKey, mode: .plate)))
            },
        ])
    }

    // MARK: Favoris

    @ViewBuilder
    private var favoritesSections: some View {
        let templates = home.favorites.value ?? []
        Section {
            if templates.isEmpty {
                if home.favorites.isLoading {
                    ProgressView()
                        .frame(maxWidth: .infinity)
                } else {
                    Text("nutrition.add.favorites.empty")
                        .font(.subheadline)
                        .foregroundStyle(.fadioInk2)
                }
            }
            ForEach(templates) { template in
                if let idea = MealIdea.from(template: template) {
                    IdeaRow(title: template.name, detail: idea.itemNames.joined(separator: ", "), totals: idea.totals) {
                        await add(idea)
                    }
                    .swipeActions(edge: .trailing) {
                        Button(role: .destructive) {
                            favoriteToDelete = template
                        } label: {
                            Label("nutrition.action.delete", systemImage: "trash")
                        }
                    }
                }
            }
        } header: {
            Text("nutrition.add.favorites.header")
        } footer: {
            Text("nutrition.add.favorites.footer")
        }

        if !home.habits.isEmpty {
            Section("nutrition.add.habits") {
                ForEach(Array(home.habits.prefix(10).enumerated()), id: \.offset) { entry in
                    let item = entry.element
                    IdeaRow(title: item.name, detail: Format.grams(item.draft.grams), totals: item.nutrition) {
                        await add([item])
                    }
                }
            }
        }

        let recipes = home.recipes.compactMap(MealIdea.from(recipe:))
        if !recipes.isEmpty {
            Section("nutrition.add.recipes") {
                ForEach(recipes) { idea in
                    IdeaRow(title: idea.name, detail: nil, totals: idea.totals) {
                        await add(idea)
                    }
                }
            }
        }
    }

    // MARK: Hier, autre jour

    @ViewBuilder
    private func mealsSection(on source: DayKey) -> some View {
        let state = home.meals(on: source)
        let meals = (state.value ?? []).filter { !$0.items.isEmpty }
        Section {
            if meals.isEmpty {
                if state.isLoading || (state.value == nil && state.error == nil) {
                    ProgressView()
                        .frame(maxWidth: .infinity)
                } else if let error = state.error, state.value == nil {
                    Text(verbatim: error.userMessage)
                        .font(.subheadline)
                        .foregroundStyle(.fadioInk2)
                } else {
                    Text("nutrition.add.day.empty")
                        .font(.subheadline)
                        .foregroundStyle(.fadioInk2)
                }
            }
            ForEach(meals) { meal in
                IdeaRow(title: NutritionText.slotName(meal.mealSlotKey ?? "", slots: today.mealSlots),
                        detail: meal.items.compactMap(\.name).joined(separator: ", "),
                        totals: meal.totals,
                        actionTitle: "nutrition.add.copy") {
                    await copy(meal)
                }
            }
        } header: {
            context.dayText(context.startOfDay(source), .dateTime.weekday(.wide).day().month(.wide))
        } footer: {
            Text("nutrition.add.copy.footer \(NutritionText.slotNameInSentence(slotKey, slots: today.mealSlots))")
        }
    }

    private var dayStrip: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: FadioSpacing.xs) {
                ForEach(2...NutritionHomeModel.historyDays, id: \.self) { offset in
                    let candidate = day.adding(days: -offset)
                    let date = context.startOfDay(candidate)
                    let selected = candidate == otherDay
                    Button {
                        otherDay = candidate
                        Haptics.selection()
                    } label: {
                        VStack(spacing: 2) {
                            context.dayText(date, .dateTime.weekday(.abbreviated))
                                .font(.caption.weight(.semibold))
                            context.dayText(date, .dateTime.day())
                                .font(.headline.monospacedDigit())
                        }
                        .foregroundStyle(selected ? Color.fadioVioletText : Color.fadioInk)
                        .frame(minWidth: 52, minHeight: 56)
                        .background(selected ? Color.fadioViolet.opacity(0.16) : Color.fadioSurface,
                                    in: RoundedRectangle(cornerRadius: FadioRadius.control, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(context.dayText(date, .dateTime.weekday(.wide).day().month(.wide)))
                    .accessibilityAddTraits(selected ? .isSelected : [])
                }
            }
            .padding(.vertical, 4)
        }
    }

    // MARK: Gestes

    private var loadKey: String {
        switch source {
        case .favorites: return "favorites"
        case .yesterday: return yesterday.rawValue
        case .otherDay: return otherDay?.rawValue ?? "none"
        }
    }

    private func loadSelectedDay() async {
        switch source {
        case .favorites:
            return
        case .yesterday:
            await home.loadMeals(on: yesterday)
        case .otherDay:
            if let otherDay { await home.loadMeals(on: otherDay) }
        }
        if day != today.day {
            await home.loadMeals(on: day)
        }
    }

    private func finish(_ ok: Bool) {
        busy = false
        if ok {
            Haptics.success()
            dismiss()
        } else {
            Haptics.warning()
        }
    }

    private func add(_ idea: MealIdea) async {
        busy = true
        finish(await home.add(idea, to: slotKey, day: day, dayMeals: dayMeals))
    }

    private func add(_ items: [ReadyItem]) async {
        busy = true
        finish(await home.add(items, to: slotKey, day: day, dayMeals: dayMeals))
    }

    private func copy(_ meal: Meal) async {
        busy = true
        finish(await home.copy(meal, to: slotKey, day: day, dayMeals: dayMeals))
    }

    private var deleteBinding: Binding<Bool> {
        Binding(get: { favoriteToDelete != nil }, set: { if !$0 { favoriteToDelete = nil } })
    }
}

/// Une ligne « idée » : nom, détail, macros écrites, et un bouton d'ajout (44 pt).
private struct IdeaRow: View {
    let title: String
    let detail: String?
    let totals: NutritionValues
    var actionTitle: LocalizedStringKey = "nutrition.add.action"
    let action: () async -> Void

    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: FadioSpacing.xs))
            : AnyLayout(HStackLayout(alignment: .center, spacing: FadioSpacing.s))
        layout {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 4) {
                    Text(verbatim: title)
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(.fadioInk)
                    if let kcal = totals.kcal {
                        Text(verbatim: "· \(NutritionText.kcal(kcal))")
                            .font(.subheadline.monospacedDigit())
                            .foregroundStyle(.fadioInk2)
                    }
                }
                if let detail, !detail.isEmpty {
                    Text(verbatim: detail)
                        .font(.caption)
                        .foregroundStyle(.fadioInk2)
                        .lineLimit(typeSize.isAccessibilitySize ? nil : 2)
                }
                ItemMacrosLine(values: totals)
            }
            .accessibilityElement(children: .combine)
            if !typeSize.isAccessibilitySize { Spacer(minLength: 4) }
            Button {
                Task { await action() }
            } label: {
                Text(actionTitle)
            }
            .buttonStyle(.fadioSecondary)
            .accessibilityHint(Text(verbatim: title))
        }
        .padding(.vertical, 4)
    }
}
