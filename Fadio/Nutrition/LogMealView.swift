import SwiftUI
import FadioFeatures

/// « Ajouter à un repas » : recherche, récents, fréquents, recettes, saisie libre et analyse IA.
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

private enum HistoryKind: Hashable {
    case recent, frequent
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
    @State private var selection: FoodSelection?
    @State private var showsFreeform = false
    @State private var historyKind: HistoryKind = .recent

    private var slotName: String { NutritionText.slotName(model.slotKey, slots: model.slots) }

    var body: some View {
        List {
            if !model.added.isEmpty {
                addedSection
            }
            if model.trimmedQuery.isEmpty {
                historySection
                if !(model.recipes.value ?? []).isEmpty {
                    recipesSection
                }
            } else {
                aiSection
                resultsSection
            }
            Section {
                Button {
                    showsFreeform = true
                } label: {
                    Label("nutrition.log.freeform", systemImage: "square.and.pencil")
                        .frame(minHeight: 44)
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
        }
        .navigationTitle(Text(verbatim: slotName))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { toolbar }
        .sheet(item: $selection) { selected in
            FoodDetailView(selection: selected, slotName: slotName) { choice in
                if let recipe = selected.recipe {
                    return await model.add(recipe, grams: choice.grams, quantity: choice.quantity, unit: choice.unit.label)
                }
                return await model.add(selected.food, choice: choice)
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

    @ViewBuilder
    private var historySection: some View {
        Section {
            Picker("nutrition.log.history", selection: $historyKind) {
                Text("nutrition.log.recent").tag(HistoryKind.recent)
                Text("nutrition.log.frequent").tag(HistoryKind.frequent)
            }
            .pickerStyle(.segmented)
            .listRowBackground(Color.clear)

            let state = historyKind == .recent ? model.recent : model.frequent
            switch state {
            case .idle, .loading(nil):
                HStack { Spacer(); ProgressView(); Spacer() }
                    .accessibilityLabel(Text("state.loading"))
            case .failed(let error, nil):
                Text(verbatim: error.userMessage)
                    .foregroundStyle(.fadioInk2)
            default:
                let items = state.value ?? []
                if items.isEmpty {
                    Text("nutrition.log.history.empty")
                        .foregroundStyle(.fadioInk2)
                } else {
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
        } header: {
            Text("nutrition.log.history")
        }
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
        ToolbarItem(placement: .primaryAction) {
            Button {
                router.present(.nutrition(.camera(day: model.day, slotKey: model.slotKey, mode: .auto)))
            } label: {
                Image(systemName: "camera.viewfinder")
            }
            .accessibilityLabel(Text("nutrition.log.camera"))
        }
    }

    private var slotBinding: Binding<String> {
        Binding(get: { model.slotKey }, set: { key in Task { await model.changeSlot(key) } })
    }

    private var reviewBinding: Binding<Bool> {
        Binding(
            get: { if case .review = model.analysis { return true } else { return false } },
            set: { presented in if !presented, case .review = model.analysis { model.analysis = .idle } }
        )
    }

    private var writeErrorBinding: Binding<Bool> {
        Binding(get: { model.writeError != nil }, set: { if !$0 { model.writeError = nil } })
    }
}
