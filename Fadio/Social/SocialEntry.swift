import SwiftUI
import FadioFeatures

// Points d'entrée du domaine Social (lot 5). Contrat avec la coquille : ne pas renommer.

/// Une feuille du domaine Social, avec sa propre pile de navigation.
struct SocialSheetView: View {
    let route: SocialSheet
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            content
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("action.done") { dismiss() }
                    }
                }
                .navigationDestination(for: YouSheet.self) { next in
                    YouRouteContent(route: next)
                }
        }
    }

    @ViewBuilder
    private var content: some View {
        switch route {
        case .challenges: SocialChallengesScreen()
        case .newChallenge: SocialNewChallengeView()
        case .leaderboard: SocialLeaderboardScreen()
        case .privacy: SocialPrivacyView()
        case .invite: SocialInviteView()
        case .sharedWorkout(let postId): SocialSharedWorkoutView(postID: postId)
        }
    }
}
