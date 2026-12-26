import SwiftUI
import FadioFeatures

/// Onglet Recherche (rôle `.search` d'iOS 26) : exercices, séances passées, programmes,
/// puis les écrans et gestes de l'app. Les aliments s'y brancheront avec le lot Nutrition.
struct SearchScreen: View {
    @Environment(AppRouter.self) private var router
    @Environment(TodayModel.self) private var today
    @Environment(GlobalSearchModel.self) private var search
    @Environment(\.fadioContext) private var context

    private var results: [AppDestination] {
        search.hasQuery ? AppDestinations.matching(search.query, limit: 20) : AppDestinations.listed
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
                                Text(verbatim: destination.title).foregroundStyle(.fadioInk)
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
                        hit.open(with: router)
                    } label: {
                        SearchHitRow(hit: hit, query: search.query, context: context)
                    }
                    .buttonStyle(.plain)
                }
            } header: {
                Text(title)
            }
        }
    }
}

/// Rien trouvé : la mascotte à la loupe et une piste.
private struct SearchEmptyState: View {
    let query: String

    var body: some View {
        FadioEmptyState(pose: .search, title: "today.search.empty \(query)", message: "today.search.empty.detail")
    }
}
