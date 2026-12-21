// Fichier du domaine Nutrition (agent Nutrition). Les cas marqués CONTRAT sont utilisés par
// d'autres domaines : ne pas les renommer. Ajouter des cas est libre.

public enum NutritionSheet: Hashable, Sendable {
    /// CONTRAT : ajouter à un repas. `slotKey` nil = deviné à l'heure ; `query` = recherche pré-remplie.
    case logMeal(day: DayKey, slotKey: String?, query: String?)
    /// CONTRAT : voir / modifier un repas existant.
    case editMeal(day: DayKey, mealId: String)
    /// CONTRAT : mes recettes.
    case recipes
    /// CONTRAT : mes aliments perso.
    case myFoods
    /// Le « + » d'un repas : favoris, hier, autre jour, et les raccourcis (chercher, scanner, photo).
    case addToMeal(day: DayKey, slotKey: String)
    /// Le jeûne (gardé sur cet iPhone).
    case fasting
    /// La liste de courses (gardée sur cet iPhone).
    case shoppingList
}

public enum CameraMode: String, Hashable, Sendable {
    /// Un seul viseur : le code-barres se lit seul, l'assiette se photographie.
    case auto
    case barcode
    case plate
}

public enum NutritionFullScreen: Hashable, Sendable {
    /// CONTRAT : le viseur unique (code-barres / photo d'assiette).
    case camera(day: DayKey, slotKey: String?, mode: CameraMode)
}
