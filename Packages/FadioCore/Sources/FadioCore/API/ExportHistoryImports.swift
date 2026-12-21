import Foundation

// Imports d'historique venus d'autres apps (lot Profil de la refonte, écran « Connexions et données »).
// MyFitnessPal : `POST /nutrition/import`, forme de l'app web (src/lib/mfpImport.js), qui envoie `mealType`.
// Hevy : `POST /workouts/import` (route `Endpoints.importWorkouts(json:)` du domaine Entraînement).

/// Une ligne du journal alimentaire MyFitnessPal, telle que l'app web l'envoie.
public struct MyFitnessPalImportItem: Encodable, Equatable, Sendable {
    public var date: DayKey
    /// `breakfast`, `lunch`, `dinner` ou `snack`.
    public var mealType: String
    public var name: String
    public var kcal: Double
    public var protein: Double?
    public var carbs: Double?
    public var fat: Double?
    public var saturatedFat: Double?
    public var fiber: Double?
    public var sugar: Double?
    public var sodiumMg: Double?

    public init(date: DayKey, mealType: String, name: String, kcal: Double, protein: Double? = nil, carbs: Double? = nil,
                fat: Double? = nil, saturatedFat: Double? = nil, fiber: Double? = nil, sugar: Double? = nil, sodiumMg: Double? = nil) {
        self.date = date
        self.mealType = mealType
        self.name = name
        self.kcal = kcal
        self.protein = protein
        self.carbs = carbs
        self.fat = fat
        self.saturatedFat = saturatedFat
        self.fiber = fiber
        self.sugar = sugar
        self.sodiumMg = sodiumMg
    }
}

public extension Endpoints {
    /// Importe un journal MyFitnessPal (idempotent : la même clé ne réimporte pas). En ligne.
    static func importMyFitnessPal(_ items: [MyFitnessPalImportItem], idempotencyKey: String) throws -> APIRequest {
        struct Body: Encodable { let items: [MyFitnessPalImportItem] }
        let body = try JSONCoding.encoder.encode(Body(items: items))
        return APIRequest(method: .post, path: "/nutrition/import", body: body, idempotencyKey: idempotencyKey)
    }
}
