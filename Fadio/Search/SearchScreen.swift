import SwiftUI
import FadioFeatures

/// Onglet Recherche (rôle `.search` d'iOS 26) : exercices, séances passées, programmes,
/// puis les écrans et gestes de l'app. Les aliments s'y brancheront avec le lot Nutrition.
struct SearchScreen: View {
    @Environment(AppRouter.self) private var router
    @Environment(TodayModel.self) private var today
    @Environment(GlobalSearchModel.self) private var search
    @Environment(\.fadioContext) private var context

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
            item("energy", "today.search.energy", symbol: "flame.fill") { $0.present(.today(.energy(day: $1))) },
            item("evening", "today.evening.title", symbol: "moon.stars.fill") { $0.present(.today(.evening(day: $1))) },
            item("projection", "today.weight.projection.title", symbol: "chart.line.downtrend.xyaxis") { router, _ in router.present(.today(.weightProjection)) },
            item("sleep", "today.sleep.title", symbol: "bed.double.fill") { router, _ in router.present(.today(.sleepPerformance)) },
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
        let text = search.query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return destinations }
        return destinations.filter { SearchMatcher.score($0.searchText, query: text) != nil }
    }

    private var isEmpty: Bool {
        search.hasQuery && results.isEmpty && search.exerciseHits.isEmpty
            && search.sessionHits.isEmpty && search.routineHits.isEmpty && !search.isLoading
    }

    var body: some View {
        @Bindable var search = search
        List {
            if search.hasQuery {
                hitSection("today.search.exercises", hits: search.exerciseHits)
                hitSection("today.search.sessions", hits: search.sessionHits)
                hitSection("today.search.routines", hits: search.routineHits)
            }
            if !results.isEmpty {
                Section {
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
                } header: {
                    Text("today.search.shortcuts")
                }
            }
            if search.isStale && search.hasQuery {
                Text("today.search.stale")
                    .font(.footnote)
                    .foregroundStyle(.fadioInk2)
            }
        }
        .scrollContentBackground(.hidden)
        .background(.fadioBackground)
        .overlay {
            if isEmpty {
                SearchEmptyState(query: search.query)
            }
        }
        .navigationTitle(Text("search.title"))
        .searchable(text: $search.query, prompt: Text("search.prompt"))
        .task { await search.load() }
    }

    @ViewBuilder
    private func hitSection(_ title: LocalizedStringKey, hits: [SearchHit]) -> some View {
        if !hits.isEmpty {
            Section {
                ForEach(hits) { hit in
                    Button {
                        open(hit)
                    } label: {
                        SearchHitRow(hit: hit, context: context)
                    }
                    .buttonStyle(.plain)
                }
            } header: {
                Text(title)
            }
        }
    }

    private func open(_ hit: SearchHit) {
        Haptics.selection()
        switch hit {
        case .exercise(let id, let name, _):
            router.present(.workout(.exerciseProgress(exerciseId: id, name: name)))
        case .session(let id, _, _):
            router.present(.workout(.session(id: id)))
        case .routine(let id, _):
            router.present(.workout(.routine(id: id)))
        }
    }
}

/// Une ligne de résultat : pastille, nom, détail (muscle, date de la séance…).
private struct SearchHitRow: View {
    let hit: SearchHit
    let context: FadioContext

    var body: some View {
        HStack(spacing: FadioSpacing.s) {
            FadioIconBadge(systemName: symbol, color: color, size: 32)
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: name)
                    .font(.body.weight(.semibold))
                    .foregroundStyle(.fadioInk)
                if let detail {
                    Text(verbatim: detail)
                        .font(.footnote)
                        .foregroundStyle(.fadioInk2)
                }
            }
            Spacer(minLength: 0)
            Image(systemName: "chevron.right")
                .font(.caption.weight(.bold))
                .foregroundStyle(.fadioInk3)
                .accessibilityHidden(true)
        }
        .frame(minHeight: 44)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
    }

    private var name: String {
        switch hit {
        case .exercise(_, let name, _), .session(_, let name, _), .routine(_, let name):
            return name
        }
    }

    private var detail: String? {
        switch hit {
        case .exercise(_, _, let detail):
            return detail
        case .session(_, _, let day):
            return day.map { TodayText.format($0, context: context, .dateTime.weekday(.wide).day().month(.wide)) }
        case .routine:
            return String(localized: "today.search.routine")
        }
    }

    private var symbol: String {
        switch hit {
        case .exercise: return "dumbbell.fill"
        case .session: return "clock.arrow.circlepath"
        case .routine: return "list.bullet.rectangle.fill"
        }
    }

    private var color: Color {
        switch hit {
        case .exercise: return .fadioCoral
        case .session: return .fadioSky
        case .routine: return .fadioViolet
        }
    }
}

/// Rien trouvé : la mascotte à la loupe et une piste.
private struct SearchEmptyState: View {
    let query: String

    var body: some View {
        VStack(spacing: FadioSpacing.s) {
            MascotView(pose: .search, size: 120)
                .accessibilityHidden(true)
            Text("today.search.empty \(query)")
                .font(.headline)
                .foregroundStyle(.fadioInk)
                .multilineTextAlignment(.center)
            Text("today.search.empty.detail")
                .font(.subheadline)
                .foregroundStyle(.fadioInk2)
                .multilineTextAlignment(.center)
        }
        .padding(FadioSpacing.xl)
        .accessibilityElement(children: .combine)
    }
}
