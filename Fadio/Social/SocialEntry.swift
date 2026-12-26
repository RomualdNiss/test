import SwiftUI
import FadioFeatures

// Points d'entrée du domaine Social (lot 5). Contrat avec la coquille : ne pas renommer.

/// Une feuille du domaine Social, avec sa propre pile de navigation.
struct SocialSheetView: View {
    let route: SocialSheet
    @Environment(\.dismiss) private var dismiss

    /// Une publication se quitte par « Annuler », les autres écrans par « OK ».
    private var closeTitle: LocalizedStringKey { route == .newPost ? "action.cancel" : "action.done" }

    var body: some View {
        NavigationStack {
            SocialRouteContent(route: route)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button(closeTitle) { dismiss() }
                    }
                }
                .navigationDestination(for: YouSheet.self) { next in
                    YouRouteContent(route: next)
                }
                .navigationDestination(for: SocialSheet.self) { next in
                    SocialRouteContent(route: next)
                }
        }
    }
}

/// Le contenu d'une route du domaine Social, ouvert en feuille ou poussé dans la pile d'une feuille.
private struct SocialRouteContent: View {
    let route: SocialSheet

    var body: some View {
        switch route {
        case .challenges: SocialChallengesScreen()
        case .newChallenge: SocialNewChallengeView()
        case .challengeFriend(let userId): SocialNewChallengeView(friendID: userId)
        case .leaderboard: SocialLeaderboardScreen()
        case .privacy: SocialPrivacyView()
        case .invite: SocialInviteView()
        case .findFriend(let username): SocialInviteView(query: username)
        case .qrCode: SocialQRCodeView()
        case .newPost: SocialNewPostView()
        case .sharedWorkout(let postId): SocialSharedWorkoutView(postID: postId)
        }
    }
}
