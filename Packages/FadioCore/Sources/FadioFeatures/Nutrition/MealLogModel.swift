import Foundation
import Observation

/// Ce que l'analyse IA d'un repas a donné.
public enum MealAnalysisState: Equatable {
    case idle
    case analyzing
    /// À relire et corriger avant l'enregistrement.
    case review(ParsedMealEditor)
    /// L'IA n'a rien reconnu.
    case nothingFound
    /// 503 `ai-not-configured` : il faut une clé OpenAI dans les réglages.
    case notConfigured
    /// Pas de réseau : l'analyse est en ligne seulement.
    case offline
    case failed(APIError)
}

/// Ce qu'a donné la lecture d'un code-barres.
public enum BarcodeOutcome: Equatable {
    case found(Food)
    /// Inconnu du catalogue et d'Open Food Facts : on propose de créer l'aliment.
    case notFound(barcode: String)
    case offline(barcode: String)
    case failed(APIError)
}

/// Un élément ajouté pendant cette feuille (pour l'afficher et pouvoir l'annuler).
public struct AddedMealItem: Identifiable, Equatable, Sendable {
    public let id: LocalID
    public let mealID: String
    public let name: String
    public let grams: Double
    /// Aperçu avant enregistrement (affichage seulement).
    public let estimatedKcal: Double?
}

/// « Ajouter à un repas » : recherche, historique, recettes, ajout en un geste, analyse IA.
/// Le repas du moment est réutilisé s'il existe, sinon créé hors ligne avec un identifiant local.
@MainActor
@Observable
public final class MealLogModel {
    public let day: DayKey
    public var slotKey: String
    public private(set) var slots: [MealSlot] = MealSlots.defaultKeys.map { MealSlot(key: $0) }

    public var query: String
    public private(set) var results: Loadable<[Food]> = .idle
    public private(set) var isSearchingExternally = false
    public private(set) var externalSearched = false
    public private(set) var recent: Loadable<[FoodHistoryItem]> = .idle
    public private(set) var frequent: Loadable<[FoodHistoryItem]> = .idle
    public private(set) var recipes: Loadable<[Recipe]> = .idle
    public private(set) var dayMeals: [Meal] = []
    public private(set) var added: [AddedMealItem] = []
    public var analysis: MealAnalysisState = .idle
    /// La dernière erreur d'écriture (file pleine, déconnexion…), à montrer.
    public var writeError: APIError?

    private let context: FadioContext
    private let labels: NutritionWrites.Labels
    /// Les repas créés pendant cette feuille, par moment (identifiant local).
    private var createdMeals: [String: String] = [:]
    private var catalogResults: [Food] = []
    private var externalResults: [Food] = []
    private var searchedQuery = ""

    public init(context: FadioContext, day: DayKey, slotKey: String?, query: String?,
                labels: NutritionWrites.Labels = .init()) {
        self.context = context
        self.day = day
        self.labels = labels
        self.query = query ?? ""
        self.slotKey = MealSlots.resolve(requested: slotKey, hour: day == context.today ? context.hour : 12, slots: [])
        self.requestedSlot = slotKey
    }

    /// Le moment demandé par l'appelant (nil = deviné).
    private let requestedSlot: String?

    // MARK: Chargement

    /// Réglages (moments de repas), repas du jour, historique et recettes. Hors ligne : le cache.
    public func load() async {
        let settings: Fresh<LenientObject<UserSettings>>? = try? await context.reader.fetch(Endpoints.settings())
        if let settings = settings?.value.value {
            slots = settings.resolvedMealSlots
        }
        slotKey = MealSlots.resolve(requested: requestedSlot ?? slotKey, hour: hourForGuess, slots: slots)
        let meals: Fresh<LenientList<Meal>>? = try? await context.reader.fetch(Endpoints.meals(on: day))
        if let meals { dayMeals = meals.value.items }
        await loadHistory()
        await loadRecipes()
    }

    public func loadRecipes() async {
        recipes.startLoading()
        let loaded: Loadable<LenientList<Recipe>> = await context.reader.load(Endpoints.recipes(), previous: .idle)
        recipes = loaded.map(\.items)
    }

    /// L'heure prise pour deviner : maintenant si l'on logue aujourd'hui, sinon midi (jour passé ou futur).
    private var hourForGuess: Int { day == context.today ? context.hour : 12 }

    public func loadHistory() async {
        recent.startLoading()
        frequent.startLoading()
        let r: Loadable<LenientList<FoodHistoryItem>> = await context.reader.load(
            Endpoints.foodHistory(sort: .recent, mealSlotKey: slotKey, limit: 30), previous: .idle)
        recent = r.map(\.items)
        let f: Loadable<LenientList<FoodHistoryItem>> = await context.reader.load(
            Endpoints.foodHistory(sort: .frequent, limit: 30), previous: .idle)
        frequent = f.map(\.items)
    }

    public func changeSlot(_ key: String) async {
        guard key != slotKey else { return }
        slotKey = key
        await loadHistory()
    }

    // MARK: Recherche

    public var trimmedQuery: String { query.trimmingCharacters(in: .whitespacesAndNewlines) }

    /// Cherche dans le catalogue, puis dans Open Food Facts si le catalogue répond peu.
    public func search() async {
        let q = trimmedQuery
        guard !q.isEmpty else {
            results = .idle
            catalogResults = []
            externalResults = []
            externalSearched = false
            return
        }
        if q != searchedQuery {
            externalResults = []
            externalSearched = false
        }
        searchedQuery = q
        results.startLoading()
        do {
            let found: FoodSearchResult = try await context.reader.fetchLive(Endpoints.searchFoods(q, limit: 30))
            guard q == trimmedQuery else { return }
            catalogResults = found.foods
            results = .loaded(merged(), isStale: false)
        } catch {
            guard q == trimmedQuery else { return }
            results = .failed(Self.apiError(error), previous: nil)
            return
        }
        if FoodSearchRanking.shouldSearchExternally(query: q, catalogCount: catalogResults.count) {
            await searchExternally()
        }
    }

    /// Cherche dans Open Food Facts (limité côté serveur : on ne le fait qu'une fois par recherche).
    public func searchExternally() async {
        let q = trimmedQuery
        guard q.count >= 2, !externalSearched, !isSearchingExternally else { return }
        isSearchingExternally = true
        defer { isSearchingExternally = false }
        do {
            let found: FoodSearchResult = try await context.reader.fetchLive(Endpoints.searchExternalFoods(q))
            guard q == trimmedQuery else { return }
            externalResults = found.foods
            externalSearched = true
            results = .loaded(merged(), isStale: false)
        } catch {
            externalSearched = true
        }
    }

    public var canSearchExternally: Bool { trimmedQuery.count >= 2 && !externalSearched }

    private func merged() -> [Food] {
        FoodSearchRanking.merge(catalog: catalogResults, external: externalResults,
                                history: (recent.value ?? []) + (frequent.value ?? []), query: searchedQuery)
    }

    /// L'historique filtré par la recherche en cours (affiché aussi hors ligne).
    public var matchingHistory: [FoodHistoryItem] {
        FoodSearchRanking.filter(recent.value ?? [], query: trimmedQuery)
    }

    public var matchingRecipes: [Recipe] {
        let q = FoodSearchRanking.normalize(trimmedQuery)
        let all = recipes.value ?? []
        guard !q.isEmpty else { return all }
        return all.filter { FoodSearchRanking.normalize($0.name).contains(q) }
    }

    /// La dernière quantité utilisée pour cet aliment (pour pré-remplir).
    public func lastGrams(for food: Food) -> Double? {
        ((recent.value ?? []) + (frequent.value ?? [])).first { $0.food.stableKey == food.stableKey }?.lastGrams
    }

    // MARK: Ajouts

    /// Le repas visé pour le moment choisi : déjà créé ici, déjà présent ce jour-là, ou à créer.
    public var target: NutritionWrites.MealTarget {
        if let local = createdMeals[slotKey] { return .existing(id: local) }
        if let meal = dayMeals.first(where: { $0.mealSlotKey == slotKey }) { return .existing(id: meal.id.rawValue) }
        return .new(MealDraft(date: day, mealSlotKey: slotKey))
    }

    @discardableResult
    public func add(_ food: Food, choice: PortionChoice) async -> Bool {
        guard choice.isValid else { return false }
        let estimate = choice.preview(of: food).kcal
        return await add([.food(food, grams: choice.grams, quantity: choice.quantity, unit: choice.unit.label)],
                         display: [(food.name, choice.grams, estimate)])
    }

    /// Une recette (un aliment composé côté serveur), en grammes.
    @discardableResult
    public func add(_ recipe: Recipe, grams: Double, quantity: Double? = nil, unit: String? = nil) async -> Bool {
        guard grams > 0 else { return false }
        let estimate = recipe.kcalPer100g.map { $0 * grams / 100 }
        return await add([.draft(.food(id: recipe.id, grams: grams, quantity: quantity, quantityUnit: unit), name: recipe.name)],
                         display: [(recipe.name, grams, estimate)])
    }

    /// Des éléments prêts en un geste : habitude, repas favori, repas recopié.
    @discardableResult
    public func add(_ items: [ReadyItem]) async -> Bool {
        guard !items.isEmpty else { return false }
        return await add(items.map(\.source), display: items.map { ($0.name, $0.draft.grams, $0.nutrition.kcal) })
    }

    /// Une saisie libre (nom, poids, valeurs connues).
    @discardableResult
    public func addFreeform(name: String, grams: Double, kcal: Double?, protein: Double? = nil, carbs: Double? = nil,
                            fat: Double? = nil) async -> Bool {
        let item = EditableMealItem(name: name, grams: grams, kcal: kcal, protein: protein, carbs: carbs, fat: fat)
        guard let draft = item.draft else { return false }
        return await add([.draft(draft, name: item.name)], display: [(item.name, grams, kcal)])
    }

    /// Enregistre les éléments cochés d'une analyse IA.
    @discardableResult
    public func save(_ editor: ParsedMealEditor) async -> Bool {
        guard editor.canSave else { return false }
        let display = editor.includedItems.map { ($0.name, $0.grams ?? 0, $0.kcal) }
        let ok = await add(editor.sources, display: display)
        if ok { analysis = .idle }
        return ok
    }

    private func add(_ sources: [NutritionWrites.ItemSource], display: [(String, Double, Double?)]) async -> Bool {
        // Le repas visé et son moment sont figés avant l'attente : le moment peut changer pendant l'envoi.
        let slot = slotKey
        let destination = target
        do {
            let plan = try NutritionWrites.addItems(sources, to: destination, labels: labels)
            if case .new = destination { createdMeals[slot] = plan.mealID }
            try await context.enqueue(plan)
            for (id, info) in zip(plan.itemIDs, display) {
                added.append(AddedMealItem(id: id, mealID: plan.mealID, name: info.0, grams: info.1, estimatedKcal: info.2))
            }
            writeError = nil
            return true
        } catch {
            writeError = Self.apiError(error)
            return false
        }
    }

    /// Annule un ajout de cette feuille (supprime l'élément, même s'il n'est pas encore envoyé).
    public func undo(_ item: AddedMealItem) async {
        do {
            try await context.writer.enqueue(Endpoints.deleteMealItem(mealID: item.mealID, itemID: item.id.rawValue),
                                             label: labels.removeItem(item.name), produces: nil)
            added.removeAll { $0.id == item.id }
        } catch {
            writeError = Self.apiError(error)
        }
    }

    public var addedKcal: Double { added.compactMap(\.estimatedKcal).reduce(0, +) }

    // MARK: Analyse IA (en ligne seulement)

    public func analyze(text: String) async {
        let clean = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return }
        await analyze(ParseMealRequest.text(clean))
    }

    /// `jpeg` : la photo déjà réduite et compressée par l'app (voir `MealPhoto`).
    public func analyze(photo jpeg: Data) async {
        await analyze(ParseMealRequest.photo(jpegData: jpeg))
    }

    private func analyze(_ request: ParseMealRequest) async {
        analysis = .analyzing
        do {
            let parsed: ParsedMeal = try await context.reader.fetchLive(Endpoints.parseMeal(request))
            analysis = parsed.items.isEmpty ? .nothingFound : .review(ParsedMealEditor(parsed: parsed))
        } catch {
            analysis = Self.analysisState(for: Self.apiError(error))
        }
    }

    static func analysisState(for error: APIError) -> MealAnalysisState {
        if error.isAINotConfigured { return .notConfigured }
        if error.kind == .transport { return .offline }
        return .failed(error)
    }

    // MARK: Code-barres

    public func lookup(barcode: String) async -> BarcodeOutcome {
        do {
            let result: BarcodeLookupResult = try await context.reader.fetchLive(Endpoints.foodByBarcode(barcode))
            if let food = result.food { return .found(food) }
            return .notFound(barcode: barcode)
        } catch {
            let apiError = Self.apiError(error)
            switch apiError.kind {
            case .notFound: return .notFound(barcode: barcode)
            case .transport: return .offline(barcode: barcode)
            default: return .failed(apiError)
            }
        }
    }

    public static func apiError(_ error: Error) -> APIError {
        (error as? APIError) ?? APIError(kind: .transport, detail: String(describing: error))
    }
}
