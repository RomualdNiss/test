import SwiftUI
import FadioFeatures

// Points d'entrée du domaine Nutrition (agent « Nutrition »). Contrat avec la coquille : ne pas renommer.

struct NutritionSheetView: View {
    let route: NutritionSheet

    var body: some View {
        switch route {
        case let .logMeal(day, slotKey, query):
            LogMealView(day: day, slotKey: slotKey, query: query)
        case let .editMeal(day, mealId):
            MealEditView(day: day, mealID: mealId)
        case .recipes:
            RecipesView()
        case .myFoods:
            MyFoodsView()
        }
    }
}

struct NutritionFullScreenView: View {
    let route: NutritionFullScreen

    var body: some View {
        switch route {
        case let .camera(day, slotKey, mode):
            NutritionCameraView(day: day, slotKey: slotKey, mode: mode)
        }
    }
}

/// Rien à injecter : chaque feuille crée son modèle à partir du contexte.
struct NutritionDomain: ViewModifier {
    func body(content: Content) -> some View { content }
}
