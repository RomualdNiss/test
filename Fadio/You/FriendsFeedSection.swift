import SwiftUI
import FadioFeatures

/// Le fil des amis, réutilisable (rappel compact sur Aujourd'hui). Contrat : `FriendsFeedSection(limit:)`.
/// À poser dans un `ScrollView`/`VStack` (pas dans une `List`) ; il se charge seul et suit la synchronisation.
/// L'onglet Social a son propre fil complet (`SocialScreen`), avec les mêmes cartes.
struct FriendsFeedSection: View {
    let limit: Int
    @Environment(\.fadioContext) private var context
    @Environment(AppModel.self) private var app

    var body: some View {
        FriendsFeedContent(model: FeedModel(context: context, currentUserID: app.profile?.id, pageSize: max(limit, 1)),
                           limit: limit)
    }
}

private struct FriendsFeedContent: View {
    @State private var model: FeedModel
    let limit: Int
    @Environment(AppModel.self) private var app
    @Environment(AppRouter.self) private var router

    init(model: FeedModel, limit: Int) {
        _model = State(wrappedValue: model)
        self.limit = limit
    }

    var body: some View {
        VStack(alignment: .leading, spacing: FadioSpacing.s) {
            FadioSectionHeader("you.feed.title") {
                Button("social.feed.seeAll") { router.show(.social) }
                    .foregroundStyle(.fadioVioletText)
                    .frame(minHeight: 44)
            }
            if model.state.isStale { YouStaleNote() }
            switch model.state {
            case .idle, .loading(.none):
                SocialPostSkeleton()
                .accessibilityElement()
                .accessibilityLabel(Text("state.loading"))
            case .failed(let error, .none):
                FadioCard {
                    Text(verbatim: error.userMessage)
                        .foregroundStyle(.fadioInk2)
                    Button("action.retry") { Task { await model.load() } }
                        .buttonStyle(.fadioSecondary)
                }
            default:
                if model.items.isEmpty {
                    FadioCard {
                        Text("you.feed.empty")
                            .foregroundStyle(.fadioInk2)
                        Button("you.feed.findFriends") { router.present(.social(.invite)) }
                            .buttonStyle(.fadioSecondary)
                    }
                } else {
                    ForEach(model.items.prefix(limit)) { item in
                        SocialPostCard(item: item, model: model)
                    }
                }
            }
        }
        .task(id: app.syncGeneration) { await model.load() }
        .youWriteErrorAlert($model.writeError)
    }
}
