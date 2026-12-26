import SwiftUI
import FadioFeatures

/// Un écran ou un geste de l'app que la recherche sait ouvrir (onglet Recherche et champ « Noter quelque chose »).
struct AppDestination: Identifiable {
    let id: String
    let title: String
    /// Les autres mots qui y mènent, jamais affichés.
    let aliases: [String]
    let symbol: String
    /// Montré dans l'onglet Recherche avant d'écrire ; les autres n'apparaissent qu'en cherchant.
    let isListed: Bool
    let open: @MainActor (AppRouter, DayKey) -> Void

    func score(_ query: String) -> Int? {
        ([title] + aliases).compactMap { SearchMatcher.score($0, query: query) }.max()
    }

    /// Le nom entier de l'écran, ou l'un de ses autres noms : « jeûne », « liste de courses ».
    func isNamed(_ query: String) -> Bool {
        let wanted = SearchMatcher.normalize(query)
        return !wanted.isEmpty && ([title] + aliases).contains { SearchMatcher.normalize($0) == wanted }
    }
}

enum AppDestinations {
    /// Les écrans qui répondent, les plus proches d'abord.
    static func matching(_ query: String, limit: Int = 8) -> [AppDestination] {
        var scored: [(item: AppDestination, score: Int)] = []
        for item in all {
            if let score = item.score(query) { scored.append((item: item, score: score)) }
        }
        // À score égal, l'ordre de la liste : les écrans les plus utiles y sont en premier.
        let sorted = scored.enumerated().sorted { a, b in
            a.element.score == b.element.score ? a.offset < b.offset : a.element.score > b.element.score
        }
        return sorted.prefix(limit).map { $0.element.item }
    }

    static var listed: [AppDestination] { all.filter(\.isListed) }

    static let all: [AppDestination] = main + more

    private static let main: [AppDestination] = [
        item("meal", "today.add.meal", symbol: "fork.knife", ["repas", "manger", "aliment", "food"]) {
            $0.present(.nutrition(.logMeal(day: $1, slotKey: nil, query: nil)))
        },
        item("photo", "actions.photo", symbol: "camera.fill", ["scanner", "code-barres", "barcode", "assiette", "plate photo"]) {
            $0.present(.nutrition(.camera(day: $1, slotKey: nil, mode: .auto)))
        },
        item("water", "today.add.water", symbol: "drop.fill", ["hydratation", "boire", "drink"]) { $0.present(.today(.water(day: $1))) },
        item("weight", "today.add.weight", symbol: "scalemass", ["poids", "balance", "weight"]) { $0.present(.today(.weight(day: $1))) },
        item("recovery", "today.add.recovery", symbol: "bed.double", ["sommeil", "courbatures", "humeur", "sleep", "soreness", "mood"]) {
            $0.present(.today(.recovery(day: $1)))
        },
        item("recipes", "nutrition.home.recipes", symbol: "book") { router, _ in router.present(.nutrition(.recipes)) },
        item("myFoods", "nutrition.home.myFoods", symbol: "star") { router, _ in router.present(.nutrition(.myFoods)) },
        item("programs", "search.programs", symbol: "list.bullet.rectangle", ["routine"]) { router, _ in router.present(.workout(.programs)) },
        item("exercises", "search.exercises", symbol: "dumbbell") { router, _ in router.present(.workout(.exerciseCatalog)) },
        item("history", "search.history", symbol: "clock.arrow.circlepath", ["séances passées", "past workouts"]) { router, _ in
            router.present(.workout(.history))
        },
        item("energy", "today.search.energy", symbol: "flame.fill", ["calories", "dépense", "burned"]) { $0.present(.today(.energy(day: $1))) },
        item("evening", "today.evening.title", symbol: "moon.stars.fill") { $0.present(.today(.evening(day: $1))) },
        item("projection", "today.weight.projection.title", symbol: "chart.line.downtrend.xyaxis") { router, _ in
            router.present(.today(.weightProjection))
        },
        item("sleep", "today.sleep.title", symbol: "bed.double.fill") { router, _ in router.present(.today(.sleepPerformance)) },
        item("insight", "today.menu.insights", symbol: "text.bubble") { router, _ in router.present(.today(.insight(periodStart: nil))) },
        item("quality", "today.menu.dataQuality", symbol: "checkmark.shield") { router, _ in router.present(.today(.dataQuality)) },
        item("badges", "search.badges", symbol: "rosette", ["médailles", "medals"]) { router, _ in router.present(.you(.badges)) },
        item("objectives", "search.objectives", symbol: "target") { router, _ in router.present(.you(.objectives)) },
        item("friends", "social.friends", symbol: "person.2") { router, _ in router.present(.you(.friends)) },
        item("notifications", "social.notifications", symbol: "bell") { router, _ in router.present(.you(.notifications)) },
        item("profile", "search.profile", symbol: "person.crop.circle", ["compte", "account"]) { router, _ in router.showProfile() },
        item("settings", "search.settings", symbol: "gearshape", ["paramètres", "préférences", "preferences"]) { router, _ in
            router.present(.settings(.settings))
        },
    ]

    private static let more: [AppDestination] = [
        extra("fasting", "nutrition.fasting.title", symbol: "timer", ["jeûne intermittent", "fast"]) { $0.present(.nutrition(.fasting)) },
        extra("shopping", "nutrition.shopping.title", symbol: "cart", ["courses", "groceries"]) { $0.present(.nutrition(.shoppingList)) },
        extra("goalPlan", "settings.goalPlan.title", symbol: "slider.horizontal.3",
              ["changer mon objectif", "objectif calories", "macros", "calorie goal", "change my goal"]) { $0.present(.settings(.goalPlan)) },
        extra("progression", "workout.progression.title", symbol: "chart.line.uptrend.xyaxis", ["records", "1RM", "max"]) {
            $0.present(.workout(.progression))
        },
        extra("load", "workout.load.title", symbol: "chart.bar.fill", ["volume"]) { $0.present(.workout(.trainingLoad)) },
        extra("plates", "workout.plates.title", symbol: "circle.circle", ["calculateur de disques", "plate calculator"]) {
            $0.present(.workout(.plates(weightKg: nil)))
        },
        extra("warmup", "workout.warmup.title", symbol: "flame", []) { $0.present(.workout(.warmup(weightKg: nil))) },
        extra("express", "workout.express.title", symbol: "bolt.fill", ["séance rapide", "quick workout"]) { $0.present(.workout(.express)) },
        extra("duo", "workout.duo.title", symbol: "person.2.fill", ["duo"]) { $0.present(.workout(.duo)) },
        extra("schedule", "workout.schedule.title", symbol: "calendar.badge.plus", ["planning", "calendrier", "calendar"]) {
            $0.present(.workout(.schedule(routineId: nil)))
        },
        extra("weightHistory", "you.weight.title", symbol: "chart.xyaxis.line", ["mensurations", "courbe de poids", "measurements"]) {
            $0.present(.you(.weightHistory))
        },
        extra("progressPhotos", "you.progress.title", symbol: "photo.on.rectangle", ["avant après", "before after"]) {
            $0.present(.you(.progressPhotos))
        },
        extra("recap", "recap.title", symbol: "chart.pie.fill", ["statistiques", "récap", "recap"]) { $0.present(.you(.recap)) },
        extra("month", "search.month", symbol: "calendar", ["objectifs du mois", "monthly goals"]) { $0.present(.you(.monthGoals)) },
        extra("coach", "you.coach.title", symbol: "text.bubble.fill", ["bilan"]) { $0.present(.you(.weeklyCoach)) },
        extra("journal", "you.journal.title", symbol: "tablecells", ["tableau", "calendrier"]) { $0.present(.you(.journal)) },
        extra("challenges", "social.section.challenges", symbol: "flag.checkered", ["défi"]) { $0.present(.social(.challenges)) },
        extra("newChallenge", "social.challenge.new", symbol: "plus.circle", ["créer un défi", "lancer un défi"]) { $0.present(.social(.newChallenge)) },
        extra("leaderboard", "you.leaderboard.title", symbol: "list.number", ["podium", "ranking"]) { $0.present(.social(.leaderboard)) },
        extra("invite", "social.invite.title", symbol: "person.badge.plus", ["inviter des amis", "partager mon profil", "QR code", "invite friends"]) { $0.present(.social(.invite)) },
        extra("newPost", "social.post.new", symbol: "square.and.pencil", ["publier", "quoi de neuf", "post"]) { $0.present(.social(.newPost)) },
        extra("qrCode", "social.qr.title", symbol: "qrcode", ["partager mon profil", "scan"]) { $0.present(.social(.qrCode)) },
        extra("privacy", "social.privacy.title", symbol: "hand.raised.fill", ["confidentialité", "qui voit mon profil", "privacy"]) { $0.present(.social(.privacy)) },
        extra("reminders", "settings.reminders.title", symbol: "alarm", ["rappel", "reminder"]) { $0.present(.settings(.reminders)) },
        extra("notificationSettings", "settings.notifications.manage", symbol: "bell.badge",
              ["activer les notifications", "couper les notifications", "alertes", "turn off notifications"]) { $0.present(.settings(.notifications)) },
        extra("cycle", "settings.cycle.title", symbol: "drop.circle", ["règles", "period"]) { $0.present(.settings(.cycle)) },
        extra("vacation", "settings.vacation.title", symbol: "beach.umbrella", ["pause"]) { $0.present(.settings(.vacation)) },
        extra("connections", "you.connections.title", symbol: "link", ["Apple Santé", "Apple Health", "Garmin", "ChatGPT", "Hevy", "MyFitnessPal"]) {
            $0.present(.you(.connections))
        },
        extra("imports", "settings.imports.title", symbol: "square.and.arrow.down", ["importer"]) { $0.present(.settings(.imports)) },
        extra("data", "settings.data.title", symbol: "externaldrive", ["exporter", "export", "supprimer mon compte", "delete my account"]) {
            $0.present(.settings(.data))
        },
    ]

    private static func item(_ id: String, _ key: String, symbol: String, _ aliases: [String] = [], isListed: Bool = true,
                             open: @escaping @MainActor (AppRouter, DayKey) -> Void) -> AppDestination {
        AppDestination(id: id, title: String(localized: String.LocalizationValue(key)), aliases: aliases,
                       symbol: symbol, isListed: isListed, open: open)
    }

    private static func extra(_ id: String, _ key: String, symbol: String, _ aliases: [String],
                              open: @escaping @MainActor (AppRouter) -> Void) -> AppDestination {
        item(id, key, symbol: symbol, aliases, isListed: false) { router, _ in open(router) }
    }
}
