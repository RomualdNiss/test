import Foundation
import Observation

/// Créer ou modifier un aliment perso (valeurs pour 100 g), y compris depuis un code-barres inconnu.
@MainActor
@Observable
public final class FoodEditorModel {
    public let foodID: FlexibleID?
    public var name: String
    public var brand: String
    public var barcode: String
    public var kcalPer100g: Double?
    public var proteinPer100g: Double?
    public var carbsPer100g: Double?
    public var fatPer100g: Double?
    public var fiberPer100g: Double?
    public var sugarPer100g: Double?
    public var servingSizeG: Double?
    public var portions: [Portion]
    public private(set) var isSaved = false
    public var writeError: APIError?
    private let context: FadioContext

    public init(context: FadioContext, food: Food? = nil, barcode: String? = nil) {
        self.context = context
        foodID = food?.id
        name = food?.name ?? ""
        brand = food?.brand ?? ""
        self.barcode = barcode ?? food?.barcode ?? ""
        kcalPer100g = food?.kcalPer100g
        proteinPer100g = food?.proteinPer100g
        carbsPer100g = food?.carbsPer100g
        fatPer100g = food?.fatPer100g
        fiberPer100g = food?.fiberPer100g
        sugarPer100g = food?.sugarPer100g
        servingSizeG = food?.servingSizeG
        portions = food?.portions ?? []
    }

    public var isNew: Bool { foodID == nil }

    /// Ce qui ne va pas, dans l'ordre d'affichage.
    public enum Problem: Equatable, Sendable {
        case missingName
        case missingKcal
        /// Plus de 900 kcal pour 100 g : impossible (la graisse pure en fait 900).
        case kcalTooHigh
        /// Une valeur négative ou des macros qui dépassent 100 g pour 100 g.
        case macrosInvalid
        case portionInvalid
    }

    public var problems: [Problem] {
        var found: [Problem] = []
        if name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { found.append(.missingName) }
        if let kcal = kcalPer100g {
            if kcal > 900 { found.append(.kcalTooHigh) }
            if kcal < 0 { found.append(.macrosInvalid) }
        } else {
            found.append(.missingKcal)
        }
        let macros = [proteinPer100g, carbsPer100g, fatPer100g].compactMap { $0 }
        let extras = [fiberPer100g, sugarPer100g].compactMap { $0 }
        if (macros + extras).contains(where: { $0 < 0 || $0 > 100 }) || macros.reduce(0, +) > 100.5 {
            if !found.contains(.macrosInvalid) { found.append(.macrosInvalid) }
        }
        if portions.contains(where: { $0.grams <= 0 || $0.label.trimmingCharacters(in: .whitespaces).isEmpty })
            || (servingSizeG ?? 1) <= 0 {
            found.append(.portionInvalid)
        }
        return found
    }

    public var canSave: Bool { problems.isEmpty }

    public func addPortion() {
        guard portions.count < FoodDraft.maxPortions else { return }
        portions.append(Portion(label: "", grams: 100))
    }

    private func cleaned(_ text: String) -> String? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    public var request: APIRequest? {
        guard canSave else { return nil }
        let cleanPortions = portions.map { Portion(label: $0.label.trimmingCharacters(in: .whitespaces), grams: $0.grams) }
        if let foodID {
            var patch = FoodPatch(name: cleaned(name), brand: cleaned(brand), kcalPer100g: kcalPer100g, proteinPer100g: proteinPer100g,
                                  carbsPer100g: carbsPer100g, fatPer100g: fatPer100g, servingSizeG: servingSizeG,
                                  portions: cleanPortions)
            patch.fiberPer100g = fiberPer100g
            patch.sugarPer100g = sugarPer100g
            patch.barcode = cleaned(barcode).flatMap(Barcode.normalized)
            return try? Endpoints.updateFood(id: foodID, patch)
        }
        var draft = FoodDraft(name: cleaned(name) ?? "", brand: cleaned(brand), kcalPer100g: kcalPer100g,
                              proteinPer100g: proteinPer100g, carbsPer100g: carbsPer100g, fatPer100g: fatPer100g,
                              servingSizeG: servingSizeG, portions: cleanPortions.isEmpty ? nil : cleanPortions,
                              barcode: cleaned(barcode).flatMap(Barcode.normalized), source: .manual)
        draft.fiberPer100g = fiberPer100g
        draft.sugarPer100g = sugarPer100g
        return try? Endpoints.createFood(draft)
    }

    /// L'identifiant local d'un aliment créé (utilisable aussitôt dans un repas, avant l'envoi).
    public private(set) var createdLocalID: LocalID?

    /// Enregistre via la file.
    @discardableResult
    public func save(label: String) async -> Bool {
        guard let request else { return false }
        let local = isNew ? LocalID() : nil
        do {
            try await context.writer.enqueue(request, label: label,
                                             produces: local.map { .init(localID: $0, jsonPointer: NutritionWrites.createdFoodIDPointer) })
            createdLocalID = local
            isSaved = true
            return true
        } catch {
            writeError = MealLogModel.apiError(error)
            return false
        }
    }

    /// L'aliment tel qu'il sera après l'enregistrement (pour l'ajouter aussitôt à un repas).
    public var savedFood: Food {
        var food = Food(id: foodID ?? createdLocalID.map { FlexibleID($0.rawValue) }, name: cleaned(name) ?? "", brand: cleaned(brand),
                        kcalPer100g: kcalPer100g, proteinPer100g: proteinPer100g, carbsPer100g: carbsPer100g,
                        fatPer100g: fatPer100g, servingSizeG: servingSizeG, portions: portions,
                        barcode: cleaned(barcode), source: FoodSource.manual.rawValue)
        food.fiberPer100g = fiberPer100g
        food.sugarPer100g = sugarPer100g
        return food
    }
}

/// Mes aliments : ceux que j'ai créés ou copiés, retrouvés par l'historique et la recherche.
/// (L'API n'a pas de liste « mes aliments » : on combine historique et recherche.)
@MainActor
@Observable
public final class MyFoodsModel {
    public var query = ""
    public private(set) var foods: Loadable<[Food]> = .idle
    private let context: FadioContext

    public init(context: FadioContext) {
        self.context = context
    }

    /// Un aliment est « à moi » s'il a un propriétaire ou s'il vient d'une saisie / copie perso.
    public static func isMine(_ food: Food) -> Bool {
        food.userId != nil || food.sourceValue == .manual || food.forkedFromFoodId != nil
    }

    public func load() async {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        foods.startLoading()
        if q.isEmpty {
            let recent: Loadable<LenientList<FoodHistoryItem>> = await context.reader.load(
                Endpoints.foodHistory(sort: .frequent, limit: 100), previous: .idle)
            foods = recent.map { list in Self.unique(list.items.map(\.food).filter(Self.isMine)) }
        } else {
            do {
                let found: FoodSearchResult = try await context.reader.fetchLive(Endpoints.searchFoods(q, limit: 50))
                foods = .loaded(Self.unique(found.foods.filter(Self.isMine)), isStale: false)
            } catch {
                foods = .failed(MealLogModel.apiError(error), previous: nil)
            }
        }
    }

    static func unique(_ foods: [Food]) -> [Food] {
        var seen = Set<String>()
        return foods.filter { seen.insert($0.stableKey).inserted }
    }
}
