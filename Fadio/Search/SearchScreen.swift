import SwiftUI
import FadioFeatures

/// Onglet Recherche (rôle `.search` d'iOS 26) : trouver un écran ou un geste de l'app.
/// Le catalogue d'exercices et les aliments s'y brancheront avec leurs lots.
struct SearchScreen: View {
    @Environment(AppRouter.self) private var router
    @Environment(TodayModel.self) private var today
    @State private var query = ""

    private struct Destination: Identifiable {
        let id: String
        let title: LocalizedStringKey
        let searchText: String
        let symbol: String
        let open: @MainActor (AppRouter, DayKey) -> Void
    }

    private var destinations: [Destination] {
        [
            item("meal", "today.add.meal", symbol: "fork.knife") { $0.present(.nutrition(.logMeal(day: $1, slotKey: nil, query: nil))) },
            item("photo", "actions.photo", symbol: "camera.fill") { $0.present(.nutrition(.camera(day: $1, slotKey: nil, mode: .auto))) },
            item("water", "today.add.water", symbol: "drop.fill") { $0.present(.today(.water(day: $1))) },
            item("weight", "today.add.weight", symbol: "scalemass") { $0.present(.today(.weight(day: $1))) },
            item("recovery", "today.add.recovery", symbol: "bed.double") { $0.present(.today(.recovery(day: $1))) },
            item("recipes", "nutrition.home.recipes", symbol: "book") { router, _ in router.present(.nutrition(.recipes)) },
            item("myFoods", "nutrition.home.myFoods", symbol: "star") { router, _ in router.present(.nutrition(.myFoods)) },
            item("programs", "search.programs", symbol: "list.bullet.rectangle") { router, _ in router.present(.workout(.programs)) },
            item("exercises", "search.exercises", symbol: "dumbbell") { router, _ in router.present(.workout(.exerciseCatalog)) },
            item("history", "search.history", symbol: "clock.arrow.circlepath") { router, _ in router.present(.workout(.history)) },
            item("insight", "today.menu.insights", symbol: "text.bubble") { router, _ in router.present(.today(.insight(periodStart: nil))) },
            item("quality", "today.menu.dataQuality", symbol: "checkmark.shield") { router, _ in router.present(.today(.dataQuality)) },
            item("badges", "search.badges", symbol: "rosette") { router, _ in router.present(.you(.badges)) },
            item("objectives", "search.objectives", symbol: "target") { router, _ in router.present(.you(.objectives)) },
            item("friends", "social.friends", symbol: "person.2") { router, _ in router.present(.you(.friends)) },
            item("notifications", "social.notifications", symbol: "bell") { router, _ in router.present(.you(.notifications)) },
            item("profile", "search.profile", symbol: "person.crop.circle") { router, _ in router.showProfile() },
            item("settings", "search.settings", symbol: "gearshape") { router, _ in router.present(.settings(.settings)) },
        ]
    }

    private func item(_ id: String, _ key: String, symbol: String,
                      open: @escaping @MainActor (AppRouter, DayKey) -> Void) -> Destination {
        Destination(id: id, title: LocalizedStringKey(key),
                    searchText: String(localized: String.LocalizationValue(key)),
                    symbol: symbol, open: open)
    }

    private var results: [Destination] {
        let text = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return destinations }
        return destinations.filter { $0.searchText.localizedStandardContains(text) }
    }

    var body: some View {
        List {
            ForEach(results) { destination in
                Button {
                    destination.open(router, today.day)
                } label: {
                    Label {
                        Text(destination.title).foregroundStyle(.fadioInk)
                    } icon: {
                        Image(systemName: destination.symbol).foregroundStyle(.fadioViolet)
                    }
                }
                .frame(minHeight: 44)
            }
        }
        .overlay {
            if results.isEmpty {
                ContentUnavailableView.search(text: query)
            }
        }
        .navigationTitle(Text("search.title"))
        .searchable(text: $query, prompt: Text("search.prompt"))
    }
}
