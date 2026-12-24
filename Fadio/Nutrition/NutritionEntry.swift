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
        case .fasting:
            FastingView()
        case .shoppingList:
            ShoppingListView()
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

/// Posé une fois à la racine connectée : le modèle de l'onglet Nutrition et la mémoire de l'iPhone
/// (objectif par repas, jeûne, liste de courses), partagés par l'onglet et ses feuilles.
@MainActor
struct NutritionDomain: ViewModifier {
    @Environment(AppModel.self) private var app
    @Environment(\.scenePhase) private var scenePhase
    @State private var holder = NutritionServicesHolder()

    func body(content: Content) -> some View {
        let services = holder.services(for: app)
        content
            .environment(services.home)
            .environment(services.memory)
            // Au lancement, au retour dans l'app, après chaque changement et après chaque envoi abouti.
            // Pas `.task(id:)` : un changement en cours de route annulerait la lecture précédente.
            .onChange(of: [app.syncGeneration, services.memory.fastingRevision, scenePhase == .active ? 1 : 0], initial: true) {
                guard scenePhase == .active, !app.isDemo, app.userID != nil, let context = app.context else { return }
                Task { await services.memory.syncFasting(context, label: String(localized: "nutrition.sync.fasting")) }
            }
    }
}

/// Les objets partagés du domaine, créés une fois par compte connecté.
@MainActor
final class NutritionServices {
    let home: NutritionHomeModel
    let memory: NutritionMemory

    init(app: AppModel) {
        let context = app.context ?? FadioContext.stub()
        home = NutritionHomeModel(context: context, labels: NutritionText.homeLabels)
        memory = NutritionMemory(store: UserDefaultsNutritionStore(defaults: .standard, accountID: app.userID))
        // En démo, rien ne sort de l'app (ni activité en direct, ni notification).
        if !app.isDemo, app.userID != nil { FastingCenter.shared.attach(memory) }
    }
}

@MainActor
final class NutritionServicesHolder {
    private var services: NutritionServices?
    private var accountID: String?

    func services(for app: AppModel) -> NutritionServices {
        if let services, accountID == app.userID { return services }
        let created = NutritionServices(app: app)
        services = created
        accountID = app.userID
        return created
    }
}
