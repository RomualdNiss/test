import Foundation

// Réponses de démo du lot Nutrition (refonte). Ce fichier appartient à ce lot seul.
// Elles remplacent les réponses communes de même clé (la dernière gagne) :
// - les repas du jour gardent les mêmes valeurs (1 110 kcal, 72 g de protéines), avec en plus les fibres,
//   sucres, AG saturés, sodium par aliment et l'heure du repas ;
// - les réglages gardent les mêmes valeurs, avec en plus les objectifs secondaires (fibres, sucres, sodium) ;
// - les repas favoris (modèles d'ajout rapide de type `meal`).
// Le serveur de démo ignore la query : `GET /nutrition/meals` rend les repas du jour pour toutes les dates ;
// l'écran écarte ce qui n'est pas du jour demandé (les onglets « Hier » et la semaine restent donc vides en démo).

extension DemoData {
    func nutritionResponses() -> [(String, String)] {
        [
            ("GET /nutrition/meals", nutritionMealsJSON),
            ("GET /settings", Self.nutritionSettingsJSON),
            ("GET /quick-entry/templates", Self.mealTemplatesJSON),
        ]
    }

    private func nutritionStamp(_ time: String) -> String { "\(today.rawValue)T\(time):00.000Z" }

    /// Petit-déjeuner 420 kcal + déjeuner 690 kcal = 1 110 kcal (comme la journée de démo).
    private var nutritionMealsJSON: String {
        Self.json(["meals": [
            ["id": 501, "date": today.rawValue, "mealSlotKey": "breakfast", "name": "Petit-déjeuner",
             "consumedAt": nutritionStamp("07:02"),
             "items": [
                ["id": 5_011, "foodItemId": 88, "name": "Flocons d'avoine", "grams": 60, "kcal": 225, "protein": 8, "carbs": 36, "fat": 4,
                 "fiber": 6, "sugar": 1, "saturatedFat": 0.7, "sodiumMg": 4, "itemSource": "food", "quantity": 60, "quantityUnit": "g"],
                ["id": 5_012, "foodItemId": 4_012, "name": "Skyr nature", "brand": "Siggi's", "grams": 150, "kcal": 95, "protein": 16,
                 "carbs": 6, "fat": 0, "fiber": 0, "sugar": 6, "saturatedFat": 0.1, "sodiumMg": 60, "itemSource": "food",
                 "quantity": 1, "quantityUnit": "serving", "foodItem": Self.skyrFood],
                ["id": 5_013, "foodItemId": 77, "name": "Banane", "grams": 110, "kcal": 100, "protein": 1, "carbs": 23, "fat": 0,
                 "fiber": 3, "sugar": 14, "saturatedFat": 0.1, "sodiumMg": 1, "itemSource": "food"],
             ],
             "totals": ["kcal": 420, "protein": 25, "carbs": 65, "fat": 4, "fiber": 9, "sugar": 21, "saturatedFat": 0.9, "sodiumMg": 65]],
            ["id": 502, "date": today.rawValue, "mealSlotKey": "lunch", "name": "Déjeuner",
             "consumedAt": nutritionStamp("11:40"),
             "items": [
                ["id": 5_021, "foodItemId": 901, "name": "Bowl poulet riz", "grams": 420, "kcal": 610, "protein": 44, "carbs": 58, "fat": 22,
                 "fiber": 5, "sugar": 4, "saturatedFat": 5.5, "sodiumMg": 980, "itemSource": "food"],
                ["id": 5_022, "foodItemId": 64, "name": "Pomme", "grams": 150, "kcal": 80, "protein": 0, "carbs": 19, "fat": 0,
                 "fiber": 4, "sugar": 15, "saturatedFat": 0, "sodiumMg": 2, "itemSource": "food"],
             ],
             "totals": ["kcal": 690, "protein": 47, "carbs": 63, "fat": 30, "fiber": 9, "sugar": 19, "saturatedFat": 5.5, "sodiumMg": 982]],
        ]])
    }

    /// La fiche d'aliment que le serveur joint à chaque élément du catalogue.
    static var skyrFood: [String: Any] { [
        "id": 4_012, "name": "Skyr nature", "brand": "Siggi's", "kcalPer100g": 63, "proteinPer100g": 10.7, "carbsPer100g": 4,
        "fatPer100g": 0.1, "fiberPer100g": 0, "sugarPer100g": 4, "saturatedFatPer100g": 0.1, "sodiumMgPer100g": 40,
        "servingSizeG": 150, "servingUnit": "g", "portions": [["label": "pot", "grams": 150]],
    ] }

    /// Les réglages communs, plus les objectifs secondaires (parité avec l'app web).
    static let nutritionSettingsJSON = json([
        "kcalInGoal": 2_100, "autoKcalGoal": true, "proteinGoal": 130, "carbsGoal": 230, "fatGoal": 70,
        "macroGoalMode": "grams", "stepGoal": 8_000, "hydrationGoal": 2.5, "basalMetabolism": 1_420, "kcalPerStep": 0.04,
        "outGoalMode": "deficit", "deficitTarget": 400,
        "goalPlan": ["level": "intermediate", "kcalInMode": "adaptive", "macroMode": "floors", "proteinFloor": 1.8, "proteinFloorUnit": "g/kg"],
        "mealSlots": [
            ["key": "breakfast", "label": "Petit-déjeuner"],
            ["key": "lunch", "label": "Déjeuner"],
            ["key": "snack", "label": "Goûter"],
            ["key": "dinner", "label": "Dîner"],
        ],
        "fiberGoal": 30, "sugarLimit": 50, "saturatedFatLimit": 20, "sodiumLimitMg": 2_400,
    ])

    static let mealTemplatesJSON = json(["templates": [
        ["id": 31, "name": "Petit-déj habituel", "type": "meal", "isFavorite": true,
         "payload": ["version": 1, "mealSlotKey": "breakfast", "mealSlotLabel": "Petit-déjeuner", "mealType": "custom", "items": [
            ["foodItemId": 88, "name": "Flocons d'avoine", "grams": 60, "quantity": 60, "quantityUnit": "g", "kcal": 225, "protein": 8, "carbs": 36, "fat": 4],
            ["foodItemId": 4_012, "name": "Skyr nature", "grams": 150, "quantity": 1, "quantityUnit": "1 pot", "kcal": 95, "protein": 16, "carbs": 6, "fat": 0],
            ["foodItemId": 77, "name": "Banane", "grams": 110, "quantity": 1, "quantityUnit": "1 banane", "kcal": 100, "protein": 1, "carbs": 23, "fat": 0],
         ]]],
        ["id": 32, "name": "Saumon patate douce", "type": "meal", "isFavorite": true,
         "payload": ["version": 1, "mealSlotKey": "dinner", "mealSlotLabel": "Dîner", "mealType": "custom", "items": [
            ["name": "Pavé de saumon", "grams": 130, "kcal": 270, "protein": 27, "carbs": 0, "fat": 18],
            ["name": "Patate douce rôtie", "grams": 200, "kcal": 180, "protein": 3, "carbs": 41, "fat": 0],
            ["name": "Haricots verts", "grams": 150, "kcal": 45, "protein": 3, "carbs": 7, "fat": 0, "fiber": 5],
         ]]],
        ["id": 33, "name": "Omelette express", "type": "meal", "isFavorite": true,
         "payload": ["version": 1, "mealSlotKey": "dinner", "mealSlotLabel": "Dîner", "mealType": "custom", "items": [
            ["name": "Omelette 3 œufs", "grams": 180, "kcal": 270, "protein": 20, "carbs": 2, "fat": 20],
            ["name": "Pain complet", "grams": 60, "kcal": 150, "protein": 6, "carbs": 26, "fat": 2],
            ["name": "Salade verte", "grams": 80, "kcal": 15, "protein": 1, "carbs": 2, "fat": 0],
         ]]],
        ["id": 34, "name": "Shake protéiné", "type": "meal", "isFavorite": true,
         "payload": ["version": 1, "mealSlotKey": "snack", "mealSlotLabel": "Goûter", "mealType": "custom", "items": [
            ["name": "Whey + lait demi-écrémé", "grams": 280, "kcal": 160, "protein": 30, "carbs": 9, "fat": 3],
         ]]],
    ]])
}
