import SwiftUI
import FadioFeatures

/// Onglet Social : le fil des amis, avec les notifications et les amis en haut.
/// Défis et classement détaillés arrivent avec le lot Social.
struct SocialScreen: View {
    @Environment(AppRouter.self) private var router

    var body: some View {
        ScrollView {
            FriendsFeedSection(limit: 20)
                .padding(.horizontal)
                .padding(.bottom, FadioSpacing.xl)
        }
        .background(.fadioBackground)
        .navigationTitle(Text("tab.social"))
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button {
                    router.present(.you(.notifications))
                } label: {
                    Image(systemName: "bell")
                }
                .accessibilityLabel(Text("social.notifications"))
            }
            ToolbarItem(placement: .primaryAction) {
                Button {
                    router.present(.you(.friends))
                } label: {
                    Image(systemName: "person.badge.plus")
                }
                .accessibilityLabel(Text("social.friends"))
            }
        }
    }
}
