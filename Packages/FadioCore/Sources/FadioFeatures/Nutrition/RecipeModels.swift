import Foundation
import Observation

/// Mes recettes : liste et suppression.
@MainActor
@Observable
public final class RecipesModel {
    public private(set) var recipes: Loadable<[Recipe]> = .idle
    public var writeError: APIError?
    private let context: FadioContext
    private var deletedIDs: Set<FlexibleID> = []

    public init(context: FadioContext) {
        self.context = context
    }

    public func load() async {
        let previous = recipes
        recipes.startLoading()
        let loaded: Loadable<LenientList<Recipe>> = await context.reader.load(Endpoints.recipes(), previous: .idle)
        let deleted = deletedIDs
        let mapped = loaded.map { $0.items.filter { !deleted.contains($0.id) } }
        if case .failed(let error, nil) = mapped, let old = previous.value {
            recipes = .failed(error, previous: old)
        } else {
            recipes = mapped
        }
    }

    public func delete(_ recipe: Recipe, label: String) async {
        do {
            try await context.writer.enqueue(Endpoints.deleteRecipe(id: recipe.id), label: label, produces: nil)
            deletedIDs.insert(recipe.id)
            if let current = recipes.value {
                recipes = .loaded(current.filter { $0.id != recipe.id }, isStale: recipes.isStale)
            }
        } catch {
            writeError = MealLogModel.apiError(error)
        }
    }
}

/// Un ingrédient en cours d'édition (quantité en grammes, hypothèse de l'API).
public struct IngredientRow: Identifiable, Equatable, Sendable {
    public let id: UUID
    public var name: String
    /// L'aliment, s'il est déjà au catalogue.
    public var foodItemId: FlexibleID?
    /// L'aliment trouvé sans identifiant (Open Food Facts) : copié dans mes aliments avant la recette.
    public var foodToCopy: Food?
    public var grams: Double

    public init(id: UUID = UUID(), name: String, foodItemId: FlexibleID?, foodToCopy: Food? = nil, grams: Double) {
        self.id = id
        self.name = name
        self.foodItemId = foodItemId
        self.foodToCopy = foodToCopy
        self.grams = grams
    }

    public init(food: Food, grams: Double) {
        self.init(name: food.name, foodItemId: food.id, foodToCopy: food.id == nil ? food : nil, grams: grams)
    }
}

/// Créer ou modifier une recette.
@MainActor
@Observable
public final class RecipeEditorModel {
    public let recipeID: FlexibleID?
    public var name: String
    public var servings: Double?
    public var ingredients: [IngredientRow]
    public private(set) var isSaved = false
    public var writeError: APIError?
    private let context: FadioContext

    public init(context: FadioContext, recipe: Recipe? = nil) {
        self.context = context
        recipeID = recipe?.id
        name = recipe?.name ?? ""
        servings = recipe?.servings
        let rows = recipe?.ingredients.compactMap { ingredient -> IngredientRow? in
            guard let id = ingredient.foodItemId else { return nil }
            return IngredientRow(name: ingredient.name ?? ingredient.food?.name ?? "", foodItemId: id,
                                 grams: ingredient.quantity ?? 100)
        } ?? []
        ingredients = rows
        originalIngredients = rows.map(Self.signature)
        hiddenIngredientCount = (recipe?.ingredients.count ?? 0) - rows.count
    }

    /// Les ingrédients du serveur que l'éditeur ne sait pas représenter (sans aliment).
    /// Tant qu'il y en a, la liste n'est jamais renvoyée : elle les effacerait.
    public let hiddenIngredientCount: Int
    private let originalIngredients: [String]

    private static func signature(_ row: IngredientRow) -> String {
        "\(row.foodItemId?.rawValue ?? "copy:\(row.name)")|\(row.grams)"
    }

    /// Vrai si l'utilisateur a touché aux ingrédients (ajout, retrait, quantité, ordre).
    public var ingredientsChanged: Bool { ingredients.map(Self.signature) != originalIngredients }

    /// Modifier les ingrédients ferait perdre ceux que l'éditeur ne montre pas.
    public var ingredientsAreLocked: Bool { hiddenIngredientCount > 0 }

    public var isNew: Bool { recipeID == nil }

    public var trimmedName: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }

    public var canSave: Bool {
        guard !trimmedName.isEmpty, (servings ?? 1) > 0,
              ingredients.allSatisfy({ $0.grams > 0 && $0.grams <= 10_000 }) else { return false }
        if isNew { return !ingredients.isEmpty }
        // Une recette existante : renommer reste possible ; changer ses ingrédients seulement s'ils sont tous connus.
        if ingredientsChanged { return !ingredientsAreLocked && !ingredients.isEmpty }
        return true
    }

    /// Le poids total de la recette (somme des ingrédients), affiché pour aider à choisir les portions.
    public var totalGrams: Double { ingredients.map(\.grams).reduce(0, +) }

    public func add(_ food: Food, grams: Double = 100) {
        ingredients.append(IngredientRow(food: food, grams: grams))
    }

    public func remove(_ id: UUID) {
        ingredients.removeAll { $0.id == id }
    }

    public func move(fromOffsets source: IndexSet, toOffset destination: Int) {
        var copy = ingredients
        let moving = source.sorted().map { copy[$0] }
        for index in source.sorted(by: >) { copy.remove(at: index) }
        let adjusted = destination - source.filter { $0 < destination }.count
        copy.insert(contentsOf: moving, at: max(0, min(adjusted, copy.count)))
        ingredients = copy
    }

    /// Les écritures : copie des aliments sans identifiant, puis création ou modification de la recette.
    public func plannedWrites(labels: NutritionWrites.Labels, recipeLabel: String) throws -> [PlannedWrite] {
        var writes: [PlannedWrite] = []
        var inputs: [RecipeIngredientInput] = []
        for row in ingredients {
            if let id = row.foodItemId {
                inputs.append(RecipeIngredientInput(foodItemId: id, quantity: row.grams))
            } else if let food = row.foodToCopy {
                let local = LocalID()
                writes.append(PlannedWrite(request: try Endpoints.createFood(FoodDraft(copying: food)),
                                           label: labels.createFood(food.name),
                                           produces: .init(localID: local, jsonPointer: NutritionWrites.createdFoodIDPointer)))
                inputs.append(RecipeIngredientInput(foodItemId: FlexibleID(local.rawValue), quantity: row.grams))
            }
        }
        if let recipeID {
            writes.append(PlannedWrite(request: try Endpoints.updateRecipe(id: recipeID,
                                                                           RecipePatch(name: trimmedName, servings: servings,
                                                                                       ingredients: ingredientsChanged ? inputs : nil)),
                                       label: recipeLabel))
        } else {
            writes.append(PlannedWrite(request: try Endpoints.createRecipe(RecipeDraft(name: trimmedName, servings: servings, ingredients: inputs)),
                                       label: recipeLabel))
        }
        return writes
    }

    public func save(labels: NutritionWrites.Labels, recipeLabel: String) async -> Bool {
        guard canSave else { return false }
        do {
            for write in try plannedWrites(labels: labels, recipeLabel: recipeLabel) {
                try await context.writer.enqueue(write.request, label: write.label, produces: write.produces)
            }
            isSaved = true
            return true
        } catch {
            writeError = MealLogModel.apiError(error)
            return false
        }
    }
}
