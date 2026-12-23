import Foundation
import Observation

/// Les valeurs d'une étiquette, dans l'ordre où elles y sont écrites (chaque « dont » suit son parent).
public enum FoodNutrient: String, CaseIterable, Hashable, Sendable {
    case kcal, protein, carbs, sugar, fat, saturatedFat, fiber, salt

    /// Une ligne « dont » : sucres sous glucides, saturés sous lipides.
    public var isDetail: Bool { self == .sugar || self == .saturatedFat }

    public static let sodiumMgPerSaltGram = 400.0

    /// La valeur pour 100 g (le sel est déduit du sodium).
    public func per100(in food: Food) -> Double? {
        switch self {
        case .kcal: return food.kcalPer100g
        case .protein: return food.proteinPer100g
        case .carbs: return food.carbsPer100g
        case .sugar: return food.sugarPer100g
        case .fat: return food.fatPer100g
        case .saturatedFat: return food.saturatedFatPer100g
        case .fiber: return food.fiberPer100g
        case .salt: return food.sodiumMgPer100g.map { $0 / Self.sodiumMgPerSaltGram }
        }
    }
}

/// Créer ou modifier un aliment perso (pour 100 g ou par portion), y compris depuis un code-barres inconnu.
/// Un aliment du catalogue commun n'est jamais changé : on en fait une copie personnelle.
@MainActor
@Observable
public final class FoodEditorModel {
    /// Comment les valeurs sont saisies : telles que sur l'étiquette.
    public enum Basis: String, CaseIterable, Hashable, Sendable {
        case per100, portion
    }

    /// L'aliment modifié sur place (le mien). Nil : création ou copie.
    public let foodID: FlexibleID?
    /// L'aliment commun dont celui-ci sera la copie personnelle.
    public let forkedFrom: FlexibleID?
    public var name: String
    public var brand: String
    public var barcode: String
    /// Les valeurs telles que saisies, dans la base choisie.
    public private(set) var typed: [FoodNutrient: Double] = [:]
    public private(set) var basis: Basis = .per100
    public var servingSizeG: Double?
    public var portions: [Portion]
    public private(set) var isSaved = false
    public var writeError: APIError?
    private let context: FadioContext
    private let ownerID: String?

    public init(context: FadioContext, food: Food? = nil, barcode: String? = nil) {
        self.context = context
        let isMine = food?.userId != nil
        foodID = isMine ? food?.id : nil
        forkedFrom = isMine ? nil : food?.id
        ownerID = food?.userId
        name = food?.name ?? ""
        brand = food?.brand ?? ""
        // Un code-barres ne désigne qu'une fiche : la copie n'en a pas, le serveur la retrouve par son origine.
        self.barcode = barcode ?? (isMine || food?.id == nil ? food?.barcode : nil) ?? ""
        servingSizeG = food?.servingSizeG
        portions = food?.portions ?? []
        if let food {
            for nutrient in FoodNutrient.allCases { typed[nutrient] = nutrient.per100(in: food) }
        }
    }

    public var isNew: Bool { foodID == nil && forkedFrom == nil }

    // MARK: Pour 100 g ou par portion

    /// Une portion connue est nécessaire pour saisir « par portion ».
    public var canUsePortion: Bool { (servingSizeG ?? 0) > 0 }

    /// Change de base et convertit ce qui est déjà saisi.
    public func switchBasis(to next: Basis) {
        guard next != basis, next == .per100 || canUsePortion else { return }
        let portion = max(servingSizeG ?? 100, 0.1)
        let factor = next == .portion ? portion / 100 : 100 / portion
        typed = typed.mapValues { ($0 * factor * 1000).rounded() / 1000 }
        basis = next
    }

    public func value(_ nutrient: FoodNutrient) -> Double? { typed[nutrient] }
    public func set(_ value: Double?, for nutrient: FoodNutrient) { typed[nutrient] = value }

    /// La valeur pour 100 g, quelle que soit la base de saisie.
    public func per100(_ nutrient: FoodNutrient) -> Double? {
        guard basis == .portion else { return typed[nutrient] }
        guard let servingSizeG, servingSizeG > 0 else { return nil }
        return typed[nutrient].map { ($0 * 100 / servingSizeG * 1000).rounded() / 1000 }
    }

    private func setPer100(_ value: Double?, _ nutrient: FoodNutrient) {
        typed[nutrient] = basis == .per100 ? value : value.map { $0 * (servingSizeG ?? 100) / 100 }
    }

    public var kcalPer100g: Double? { get { per100(.kcal) } set { setPer100(newValue, .kcal) } }
    public var proteinPer100g: Double? { get { per100(.protein) } set { setPer100(newValue, .protein) } }
    public var carbsPer100g: Double? { get { per100(.carbs) } set { setPer100(newValue, .carbs) } }
    public var fatPer100g: Double? { get { per100(.fat) } set { setPer100(newValue, .fat) } }
    public var fiberPer100g: Double? { get { per100(.fiber) } set { setPer100(newValue, .fiber) } }
    public var sugarPer100g: Double? { get { per100(.sugar) } set { setPer100(newValue, .sugar) } }
    public var saturatedFatPer100g: Double? { get { per100(.saturatedFat) } set { setPer100(newValue, .saturatedFat) } }
    public var sodiumMgPer100g: Double? {
        per100(.salt).map { ($0 * FoodNutrient.sodiumMgPerSaltGram * 10).rounded() / 10 }
    }

    /// L'énergie d'une portion, pour comparer les deux lectures avant d'enregistrer.
    public var kcalPerPortion: Double? {
        guard let kcal = kcalPer100g, let servingSizeG, servingSizeG > 0 else { return nil }
        return kcal * servingSizeG / 100
    }

    // MARK: Vérifications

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
        let extras = [fiberPer100g, sugarPer100g, saturatedFatPer100g, per100(.salt)].compactMap { $0 }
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
            patch.saturatedFatPer100g = saturatedFatPer100g
            patch.sodiumMgPer100g = sodiumMgPer100g
            patch.barcode = cleaned(barcode).flatMap(Barcode.normalized)
            return try? Endpoints.updateFood(id: foodID, patch)
        }
        var draft = FoodDraft(name: cleaned(name) ?? "", brand: cleaned(brand), kcalPer100g: kcalPer100g,
                              proteinPer100g: proteinPer100g, carbsPer100g: carbsPer100g, fatPer100g: fatPer100g,
                              servingSizeG: servingSizeG, portions: cleanPortions.isEmpty ? nil : cleanPortions,
                              barcode: cleaned(barcode).flatMap(Barcode.normalized), source: .manual, forkedFromFoodId: forkedFrom)
        draft.fiberPer100g = fiberPer100g
        draft.sugarPer100g = sugarPer100g
        draft.saturatedFatPer100g = saturatedFatPer100g
        draft.sodiumMgPer100g = sodiumMgPer100g
        return try? Endpoints.createFood(draft)
    }

    /// L'identifiant local d'un aliment créé (utilisable aussitôt dans un repas, avant l'envoi).
    public private(set) var createdLocalID: LocalID?

    /// Enregistre via la file.
    @discardableResult
    public func save(label: String) async -> Bool {
        guard let request else { return false }
        let local = foodID == nil ? LocalID() : nil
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
        food.saturatedFatPer100g = saturatedFatPer100g
        food.sodiumMgPer100g = sodiumMgPer100g
        // À moi désormais : une seconde correction change cette fiche au lieu d'en créer une autre.
        food.userId = ownerID ?? "me"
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
