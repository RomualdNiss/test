import SwiftUI
import FadioFeatures

/// « Ajouter à un repas » : la seule feuille d'ajout de l'app, ouverte de l'accueil comme de Nutrition.
/// La recherche, puis les six façons d'ajouter, puis ce qu'on mange d'habitude (habituels, récents, fréquents,
/// favoris, hier, un autre jour).
struct LogMealView: View {
    let day: DayKey
    let slotKey: String?
    let query: String?

    @Environment(\.fadioContext) private var context
    @State private var model: MealLogModel?

    var body: some View {
        NavigationStack {
            if let model {
                LogMealContent(model: model)
            } else {
                LoadingStateView()
            }
        }
        .task {
            guard model == nil else { return }
            let created = MealLogModel(context: context, day: day, slotKey: slotKey, query: query,
                                       labels: NutritionText.writeLabels)
            model = created
            await created.load()
        }
    }
}

private enum AddSource: String, CaseIterable, Hashable {
    case usual, recent, frequent, favorites, yesterday, otherDay

    var title: LocalizedStringKey {
        switch self {
        case .usual: return "nutrition.add.usual"
        case .recent: return "nutrition.log.recent"
        case .frequent: return "nutrition.log.frequent"
        case .favorites: return "nutrition.add.favorites"
        case .yesterday: return "nutrition.add.yesterday"
        case .otherDay: return "nutrition.add.otherDay"
        }
    }
}

/// Une ligne d'aliment de la recherche : nom, marque, kcal pour 100 g, puis la ligne colorée « P/G/L ».
private struct FoodLine: View {
    let food: Food
    var detail: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            FoodRow(food: food, detail: detail)
            if food.kcalPer100g != nil {
                ItemMacrosLine(values: food.per100gValues)
                    .padding(.bottom, FadioSpacing.xxs)
            }
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

private struct LogMealContent: View {
    @Bindable var model: MealLogModel

    @Environment(AppRouter.self) private var router
    @Environment(AppModel.self) private var app
    @Environment(\.fadioContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Environment(NutritionHomeModel.self) private var home
    @Environment(TodayModel.self) private var today
    @State private var selection: FoodSelection?
    @State private var showsFreeform = false
    @State private var showsDescribe = false
    @State private var mealDescription = ""
    @State private var showsFoodEditor = false
    @State private var showsRecipes = false
    @State private var createdFood: Food?
    @State private var source: AddSource = .usual
    @State private var otherDay: DayKey?
    @State private var favoriteToDelete: MealTemplate?

    private var slotName: String { NutritionText.slotName(model.slotKey, slots: model.slots) }

    var body: some View {
        List {
            if !model.added.isEmpty {
                addedSection
            }
            if model.trimmedQuery.isEmpty {
                Section {
                    shortcuts
                        .listRowInsets(EdgeInsets())
                        .listRowBackground(Color.clear)
                }
                Section {
                    sourceChips
                        .listRowInsets(EdgeInsets())
                        .listRowBackground(Color.clear)
                }
                sourceSections
            } else {
                resultsSection
                if !model.matchingRecipes.isEmpty {
                    recipesSection
                }
                aiSection
                Section {
                    Button {
                        showsFreeform = true
                    } label: {
                        Label("nutrition.log.freeform", systemImage: "square.and.pencil")
                            .frame(minHeight: 44)
                    }
                }
            }
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .background(Color.fadioBackground.ignoresSafeArea())
        .searchable(text: $model.query, placement: .navigationBarDrawer(displayMode: .always),
                    prompt: Text("nutrition.log.search.prompt"))
        .autocorrectionDisabled()
        .task(id: model.query) {
            try? await Task.sleep(for: .milliseconds(350))
            guard !Task.isCancelled else { return }
            await model.search()
        }
        .task(id: app.syncGeneration) {
            guard app.syncGeneration > 0 else { return }
            await model.loadHistory()
            await model.loadRecipes()
        }
        .task { await home.load(day: today.day) }
        .task(id: loadedDay) {
            if let loadedDay { await home.loadMeals(on: loadedDay) }
        }
        .navigationTitle(Text(verbatim: slotName))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { toolbar }
        .sheet(item: $selection) { selected in
            FoodDetailView(selection: selected, slotName: slotName) { food, choice in
                if let recipe = selected.recipe {
                    return await model.add(recipe, grams: choice.grams, quantity: choice.quantity, unit: choice.unit.label)
                }
                return await model.add(food, choice: choice)
            }
        }
        .sheet(isPresented: $showsFreeform) {
            FreeformItemView(initialName: model.trimmedQuery, slotName: slotName) { name, grams, kcal, protein, carbs, fat in
                await model.addFreeform(name: name, grams: grams, kcal: kcal, protein: protein, carbs: carbs, fat: fat)
            }
        }
        .sheet(isPresented: reviewBinding) {
            if case .review(let editor) = model.analysis {
                MealReviewView(editor: editor, slotName: slotName) { edited in
                    await model.save(edited)
                } onCancel: {
                    model.analysis = .idle
                }
            }
        }
        .sheet(isPresented: describeBinding) {
            DescribeMealView(model: model, slotName: slotName, text: $mealDescription) {
                describeBinding.wrappedValue = false
                mealDescription = ""
            }
        }
        .sheet(isPresented: $showsFoodEditor, onDismiss: {
            // Enregistré : on passe à sa fiche, pour choisir la quantité.
            if let createdFood { selection = FoodSelection(food: createdFood) }
            createdFood = nil
        }) {
            FoodEditorView(food: nil, barcode: nil) { createdFood = $0 }
        }
        .navigationDestination(isPresented: $showsRecipes) {
            MealRecipesPage(model: model) { selection = FoodSelection(recipe: $0) }
        }
        .confirmationDialog("nutrition.favorite.delete.title", isPresented: deleteBinding, titleVisibility: .visible,
                            presenting: favoriteToDelete) { template in
            Button("nutrition.favorite.delete.action", role: .destructive) {
                Task { await home.deleteFavorite(template) }
            }
        } message: { template in
            Text("nutrition.favorite.delete.message \(template.name)")
        }
        .alert("nutrition.error.title", isPresented: writeErrorBinding) {
            Button("action.ok") { model.writeError = nil }
        } message: {
            Text(verbatim: model.writeError?.userMessage ?? "")
        }
    }

    // MARK: Sections

    private var addedSection: some View {
        Section {
            ForEach(model.added) { item in
                HStack {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundStyle(.fadioSuccess)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(verbatim: item.name)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.fadioInk)
                        Text(verbatim: Format.grams(item.grams))
                            .font(.footnote.monospacedDigit())
                            .foregroundStyle(.fadioInk2)
                    }
                    Spacer()
                    if let kcal = item.estimatedKcal {
                        Text(verbatim: NutritionText.kcal(kcal))
                            .font(.subheadline.weight(.semibold).monospacedDigit())
                            .foregroundStyle(.fadioInk2)
                    }
                }
                .frame(minHeight: 44)
                .accessibilityElement(children: .combine)
                .swipeActions {
                    Button(role: .destructive) {
                        Task { await model.undo(item) }
                    } label: {
                        Label("nutrition.log.undo", systemImage: "arrow.uturn.backward")
                    }
                }
                .accessibilityAction(named: Text("nutrition.log.undo")) {
                    Task { await model.undo(item) }
                }
            }
        } header: {
            Text("nutrition.log.added \(slotName)")
        } footer: {
            if model.addedKcal > 0 {
                Text("nutrition.log.added.footer \(NutritionText.kcal(model.addedKcal))")
            }
        }
    }

    // MARK: Les façons d'ajouter

    private var shortcuts: some View {
        ShortcutGrid(items: [
            ShortcutItem(id: "add-scan", title: "nutrition.home.scan", symbol: "barcode.viewfinder") {
                router.present(.nutrition(.camera(day: model.day, slotKey: model.slotKey, mode: .barcode)))
            },
            ShortcutItem(id: "add-photo", title: "nutrition.add.photo", symbol: "camera.fill") {
                router.present(.nutrition(.camera(day: model.day, slotKey: model.slotKey, mode: .plate)))
            },
            ShortcutItem(id: "add-describe", title: "nutrition.add.describe", symbol: "sparkles") {
                model.analysis = .idle
                showsDescribe = true
            },
            ShortcutItem(id: "add-recipes", title: "nutrition.home.recipes", symbol: "book.fill") {
                showsRecipes = true
            },
            ShortcutItem(id: "add-quick", title: "nutrition.add.quick", symbol: "bolt.fill") {
                showsFreeform = true
            },
            ShortcutItem(id: "add-food", title: "nutrition.add.newFood", symbol: "square.and.pencil") {
                showsFoodEditor = true
            },
        ], columns: 3)
    }

    private var sourceChips: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: FadioSpacing.xs) {
                    ForEach(AddSource.allCases, id: \.self) { item in
                        let isOn = source == item
                        Button {
                            guard !isOn else { return }
                            Haptics.selection()
                            source = item
                        } label: {
                            Text(item.title)
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(isOn ? Color.white : Color.fadioVioletText)
                                .padding(.horizontal, FadioSpacing.s)
                                .frame(minHeight: 44)
                                .background(isOn ? Color.fadioViolet : Color.fadioViolet.opacity(0.12), in: Capsule())
                                .contentShape(Capsule())
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(isOn ? .isSelected : [])
                        .accessibilityIdentifier("nutrition.add.source-\(item.rawValue)")
                    }
                }
            }
            .scrollClipDisabled()
            .onChange(of: source) { _, item in
                withAnimation(FadioMotion.snappy) { proxy.scrollTo(item, anchor: .center) }
            }
        }
    }

    @ViewBuilder
    private var sourceSections: some View {
        switch source {
        case .usual: usualSection
        case .recent: historySection(model.recent)
        case .frequent: historySection(model.frequent)
        case .favorites: favoritesSection
        case .yesterday: mealsSection(on: yesterday)
        case .otherDay:
            Section {
                dayStrip
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(Color.clear)
            }
            if let otherDay { mealsSection(on: otherDay) }
        }
    }

    /// En un geste, à la dernière dose.
    private var usualSection: some View {
        let items = Array(home.usuals(slotKey: model.slotKey).prefix(12))
        return Section {
            if items.isEmpty {
                if home.history.value == nil, home.history.error == nil {
                    ProgressView()
                        .frame(maxWidth: .infinity)
                } else {
                    note("nutrition.log.history.empty")
                }
            }
            ForEach(Array(items.enumerated()), id: \.offset) { entry in
                let item = entry.element
                IdeaRow(title: item.name, detail: Format.grams(item.draft.grams), totals: item.nutrition) {
                    await model.add([item])
                }
            }
        } footer: {
            if !items.isEmpty { Text("nutrition.add.usual.footer") }
        }
    }

    private func historySection(_ state: Loadable<[FoodHistoryItem]>) -> some View {
        Section {
            switch state {
            case .idle, .loading(nil):
                ProgressView()
                    .frame(maxWidth: .infinity)
                    .accessibilityLabel(Text("state.loading"))
            case .failed(let error, nil):
                Text(verbatim: error.userMessage)
                    .foregroundStyle(.fadioInk2)
            default:
                let items = state.value ?? []
                if items.isEmpty { note("nutrition.log.history.empty") }
                ForEach(items, id: \.food.stableKey) { item in
                    Button {
                        selection = FoodSelection(food: item.food, lastGrams: item.lastGrams)
                    } label: {
                        FoodLine(food: item.food, detail: item.lastGrams.map { Format.grams($0) })
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private var favoritesSection: some View {
        let templates = home.favorites.value ?? []
        return Section {
            if templates.isEmpty {
                if home.favorites.isLoading {
                    ProgressView()
                        .frame(maxWidth: .infinity)
                } else {
                    note("nutrition.add.favorites.empty")
                }
            }
            ForEach(templates) { template in
                if let idea = MealIdea.from(template: template) {
                    IdeaRow(title: template.name, detail: idea.itemNames.joined(separator: ", "), totals: idea.totals) {
                        await model.add(idea.items)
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
            if !templates.isEmpty { Text("nutrition.add.favorites.footer") }
        }
    }

    private func mealsSection(on day: DayKey) -> some View {
        let state = home.meals(on: day)
        let meals = (state.value ?? []).filter { !$0.items.isEmpty }
        return Section {
            if meals.isEmpty {
                if state.isLoading || (state.value == nil && state.error == nil) {
                    ProgressView()
                        .frame(maxWidth: .infinity)
                } else if let error = state.error, state.value == nil {
                    Text(verbatim: error.userMessage)
                        .font(.subheadline)
                        .foregroundStyle(.fadioInk2)
                } else {
                    note("nutrition.add.day.empty")
                }
            }
            ForEach(meals) { meal in
                IdeaRow(title: NutritionText.slotName(meal.mealSlotKey ?? "", slots: model.slots),
                        detail: meal.items.compactMap(\.name).joined(separator: ", "),
                        totals: meal.totals,
                        actionTitle: "nutrition.add.copy") {
                    await model.add(NutritionCopy.ready(meal))
                }
            }
        } header: {
            context.dayText(context.startOfDay(day), .dateTime.weekday(.wide).day().month(.wide))
        } footer: {
            Text("nutrition.add.copy.footer \(NutritionText.slotNameInSentence(model.slotKey, slots: model.slots))")
        }
    }

    private var dayStrip: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: FadioSpacing.xs) {
                ForEach(2...NutritionHomeModel.historyDays, id: \.self) { offset in
                    let candidate = model.day.adding(days: -offset)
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
        .scrollClipDisabled()
    }

    private func note(_ key: LocalizedStringKey) -> some View {
        Text(key)
            .font(.subheadline)
            .foregroundStyle(.fadioInk2)
    }

    private var yesterday: DayKey { model.day.adding(days: -1) }

    /// Le jour à charger pour la source affichée.
    private var loadedDay: DayKey? {
        switch source {
        case .yesterday: return yesterday
        case .otherDay: return otherDay
        default: return nil
        }
    }

    private var deleteBinding: Binding<Bool> {
        Binding(get: { favoriteToDelete != nil }, set: { if !$0 { favoriteToDelete = nil } })
    }

    /// Fermer la description oublie son analyse : sinon la relecture s'ouvrirait derrière elle.
    private var describeBinding: Binding<Bool> {
        Binding(get: { showsDescribe }, set: { shown in
            if !shown { model.analysis = .idle }
            showsDescribe = shown
        })
    }

    private var recipesSection: some View {
        Section("nutrition.log.recipes") {
            ForEach(model.matchingRecipes, id: \.id) { recipe in
                Button {
                    selection = FoodSelection(recipe: recipe)
                } label: {
                    FoodLine(food: NutritionText.food(from: recipe), detail: String(localized: "nutrition.log.recipe"))
                }
                .buttonStyle(.plain)
            }
        }
    }

    @ViewBuilder
    private var aiSection: some View {
        Section {
            if model.analysis == .idle {
                Button {
                    Task { await model.analyze(text: model.trimmedQuery) }
                } label: {
                    HStack(spacing: FadioSpacing.s) {
                        FadioIconBadge(systemName: "sparkles", color: .fadioViolet, size: 32)
                        Text("nutrition.ai.analyze \(model.trimmedQuery)")
                            .font(.subheadline.weight(.bold))
                            .foregroundStyle(.fadioVioletText)
                            .multilineTextAlignment(.leading)
                        Spacer(minLength: 0)
                    }
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(!app.isOnline)
                .opacity(app.isOnline ? 1 : 0.45)
            } else {
                AnalysisStatusView(state: model.analysis) {
                    await model.analyze(text: model.trimmedQuery)
                } openKeySettings: {
                    router.present(.settings(.openAIKey))
                } enterManually: {
                    model.analysis = .idle
                    showsFreeform = true
                }
            }
        } footer: {
            if model.analysis == .idle {
                Text(app.isOnline ? LocalizedStringKey("nutrition.ai.footer") : LocalizedStringKey("nutrition.ai.offline"))
            }
        }
    }

    @ViewBuilder
    private var resultsSection: some View {
        Section {
            switch model.results {
            case .idle, .loading(nil):
                HStack { Spacer(); ProgressView(); Spacer() }
                    .accessibilityLabel(Text("state.loading"))
            case .failed(let error, nil):
                VStack(alignment: .leading, spacing: 8) {
                    Text(verbatim: error.userMessage)
                        .foregroundStyle(.fadioInk2)
                    Button("action.retry") { Task { await model.search() } }
                        .frame(minHeight: 44)
                }
                ForEach(model.matchingHistory, id: \.food.stableKey) { item in
                    Button {
                        selection = FoodSelection(food: item.food, lastGrams: item.lastGrams)
                    } label: {
                        FoodLine(food: item.food)
                    }
                    .buttonStyle(.plain)
                }
            default:
                let foods = model.results.value ?? []
                if foods.isEmpty {
                    Text("nutrition.log.noResults \(model.trimmedQuery)")
                        .foregroundStyle(.fadioInk2)
                } else {
                    ForEach(foods, id: \.stableKey) { food in
                        Button {
                            selection = FoodSelection(food: food, lastGrams: model.lastGrams(for: food))
                        } label: {
                            FoodLine(food: food, detail: food.sourceValue == .openfoodfacts ? String(localized: "nutrition.log.off") : nil)
                        }
                        .buttonStyle(.plain)
                    }
                }
                if model.isSearchingExternally {
                    HStack(spacing: 12) {
                        ProgressView()
                        Text("nutrition.log.searchingOFF")
                    }
                    .frame(minHeight: 44)
                } else if model.canSearchExternally {
                    Button {
                        Task { await model.searchExternally() }
                    } label: {
                        Label("nutrition.log.searchOFF", systemImage: "globe")
                            .frame(minHeight: 44)
                    }
                }
            }
        } header: {
            Text("nutrition.log.results")
        }
    }

    // MARK: Barre d'outils

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        ToolbarItem(placement: .cancellationAction) {
            Button(model.added.isEmpty ? LocalizedStringKey("action.cancel") : LocalizedStringKey("action.done")) { dismiss() }
        }
        ToolbarItem(placement: .principal) {
            Menu {
                Picker("nutrition.log.slot", selection: slotBinding) {
                    ForEach(model.slots, id: \.key) { slot in
                        Text(verbatim: NutritionText.slotName(slot.key, slots: model.slots)).tag(slot.key)
                    }
                }
            } label: {
                HStack(spacing: 4) {
                    VStack(spacing: 0) {
                        Text(verbatim: slotName)
                            .font(.headline)
                        if model.day != context.today {
                            context.dayText(context.startOfDay(model.day), .dateTime.weekday(.wide).day().month())
                                .font(.caption)
                                .foregroundStyle(.fadioInk2)
                        }
                    }
                    Image(systemName: "chevron.down")
                        .font(.caption.weight(.bold))
                        .accessibilityHidden(true)
                }
                .frame(minHeight: 44)
            }
            .accessibilityLabel(Text("nutrition.log.slot.a11y \(slotName)"))
        }
    }

    private var slotBinding: Binding<String> {
        Binding(get: { model.slotKey }, set: { key in Task { await model.changeSlot(key) } })
    }

    private var reviewBinding: Binding<Bool> {
        Binding(
            get: { if !showsDescribe, case .review = model.analysis { return true } else { return false } },
            set: { presented in if !presented, case .review = model.analysis { model.analysis = .idle } }
        )
    }

    private var writeErrorBinding: Binding<Bool> {
        Binding(get: { model.writeError != nil }, set: { if !$0 { model.writeError = nil } })
    }
}

/// « Décrire mon repas » : une phrase, l'IA reconnaît les aliments, puis on relit avant d'ajouter.
private struct DescribeMealView: View {
    let model: MealLogModel
    let slotName: String
    @Binding var text: String
    /// Le repas est ajouté : fermer et repartir d'une phrase vide.
    let onAdded: () -> Void

    @Environment(AppRouter.self) private var router
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @FocusState private var isFocused: Bool

    private var trimmed: String { text.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        if case .review(let editor) = model.analysis {
            MealReviewView(editor: editor, slotName: slotName) { edited in
                let ok = await model.save(edited)
                if ok { onAdded() }
                return ok
            } onCancel: {
                model.analysis = .idle
            }
        } else {
            compose
        }
    }

    private var compose: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: FadioSpacing.m) {
                    FadioCard {
                        TextField("nutrition.describe.prompt", text: $text, axis: .vertical)
                            .lineLimit(4...10)
                            .focused($isFocused)
                            .accessibilityIdentifier("nutrition.describe.text")
                    }
                    Text(app.isOnline ? LocalizedStringKey("nutrition.ai.footer") : LocalizedStringKey("nutrition.ai.offline"))
                        .font(.footnote)
                        .foregroundStyle(.fadioInk2)
                        .padding(.horizontal, FadioSpacing.xxs)
                    if model.analysis != .idle {
                        FadioCard {
                            AnalysisStatusView(state: model.analysis) {
                                await model.analyze(text: trimmed)
                            } openKeySettings: {
                                router.present(.settings(.openAIKey))
                            } enterManually: {
                                dismiss()
                            }
                        }
                    }
                }
                .padding(FadioSpacing.m)
            }
            .scrollDismissesKeyboard(.interactively)
            .background(Color.fadioBackground.ignoresSafeArea())
            .navigationTitle("nutrition.describe.title")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("action.cancel") { dismiss() }
                }
            }
            .safeAreaInset(edge: .bottom) {
                Button {
                    isFocused = false
                    Task { await model.analyze(text: trimmed) }
                } label: {
                    Label("nutrition.describe.action", systemImage: "sparkles")
                }
                .buttonStyle(.fadioPrimary)
                .disabled(trimmed.isEmpty || !app.isOnline || model.analysis == .analyzing)
                .padding(FadioSpacing.m)
            }
            .onAppear { isFocused = true }
        }
    }
}

/// Mes recettes, à ajouter au repas en cours. Le « + » en crée une.
private struct MealRecipesPage: View {
    let model: MealLogModel
    let onSelect: (Recipe) -> Void

    @State private var isCreating = false

    var body: some View {
        List {
            Section {
                let recipes = model.recipes.value ?? []
                if recipes.isEmpty {
                    if model.recipes.isLoading {
                        ProgressView()
                            .frame(maxWidth: .infinity)
                    } else if let error = model.recipes.error {
                        Text(verbatim: error.userMessage)
                            .foregroundStyle(.fadioInk2)
                    } else {
                        Text("nutrition.recipes.empty.message")
                            .foregroundStyle(.fadioInk2)
                    }
                }
                ForEach(recipes, id: \.id) { recipe in
                    Button {
                        onSelect(recipe)
                    } label: {
                        FoodLine(food: NutritionText.food(from: recipe))
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .scrollContentBackground(.hidden)
        .background(Color.fadioBackground.ignoresSafeArea())
        .navigationTitle("nutrition.recipes.title")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button {
                    isCreating = true
                } label: {
                    Image(systemName: "plus")
                }
                .accessibilityLabel(Text("nutrition.recipes.new"))
            }
        }
        .refreshable { await model.loadRecipes() }
        .sheet(isPresented: $isCreating) {
            RecipeEditorView(recipe: nil)
        }
    }
}

/// Une ligne « idée » : nom, détail, macros écrites, et un bouton d'ajout (44 pt).
private struct IdeaRow: View {
    let title: String
    let detail: String?
    let totals: NutritionValues
    var actionTitle: LocalizedStringKey = "nutrition.add.action"
    let action: () async -> Bool

    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var isBusy = false
    /// Une coche brève : l'ajout est fait, et la feuille reste ouverte pour continuer.
    @State private var isAdded = false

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
                Task { await run() }
            } label: {
                ZStack {
                    Text(actionTitle).opacity(isAdded ? 0 : 1)
                    if isAdded {
                        Image(systemName: "checkmark")
                            .accessibilityLabel(Text("nutrition.add.done"))
                    }
                }
            }
            .buttonStyle(.fadioSecondary)
            .disabled(isBusy)
            .accessibilityHint(Text(verbatim: title))
        }
        .padding(.vertical, 4)
    }

    private func run() async {
        isBusy = true
        let ok = await action()
        isBusy = false
        guard ok else {
            Haptics.warning()
            return
        }
        Haptics.success()
        isAdded = true
        try? await Task.sleep(for: .seconds(1.2))
        isAdded = false
    }
}
