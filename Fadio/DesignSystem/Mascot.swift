import SwiftUI

/// Les poses de la mascotte (assets « mascot-… »). Usage par écran : docs/redesign/03-direction-artistique.md.
enum MascotPose: String, CaseIterable {
    case hello, letsgo, celebrate, jump, thumbs
    case apple, hydrate, flame, lift, run, chrono
    case insights, tip, search
    case rest, nap, sad
    case icon

    var imageName: String { "mascot-\(rawValue)" }
}

/// La mascotte, toujours décorative : le texte à côté porte le sens pour VoiceOver.
struct MascotView: View {
    let pose: MascotPose
    var size: CGFloat = 96

    var body: some View {
        Image(pose.imageName)
            .resizable()
            .interpolation(.high)
            .scaledToFit()
            .frame(width: size, height: size)
            .accessibilityHidden(true)
    }
}
