import SwiftUI

// Quand il n'y a rien à montrer : toujours la mascotte, un titre, une phrase, et un bouton s'il y a quelque chose à
// faire. Trois tailles : une page (`FadioEmptyState`), une carte (`FadioEmptyCard`), une ligne (`FadioEmptyLine`).

/// Une page ou une liste vide : centrée dans la place disponible.
struct FadioEmptyState<Actions: View>: View {
    private let pose: MascotPose
    private let title: Text
    private let message: Text?
    private let actions: Actions

    init(pose: MascotPose, title: Text, message: Text?, @ViewBuilder actions: () -> Actions) {
        self.pose = pose
        self.title = title
        self.message = message
        self.actions = actions()
    }

    init(pose: MascotPose, title: LocalizedStringKey, message: LocalizedStringKey? = nil, @ViewBuilder actions: () -> Actions) {
        self.init(pose: pose, title: Text(title), message: message.map { Text($0) }, actions: actions)
    }

    var body: some View {
        ContentUnavailableView {
            VStack(spacing: FadioSpacing.s) {
                MascotView(pose: pose, size: 112)
                title
                    .font(.title3.weight(.heavy))
                    .foregroundStyle(Color.fadioInk)
                    .multilineTextAlignment(.center)
            }
        } description: {
            message
                .font(.subheadline)
                .foregroundStyle(Color.fadioInk2)
        } actions: {
            VStack(spacing: FadioSpacing.xs) { actions }
                .frame(maxWidth: 320)
        }
    }
}

extension FadioEmptyState where Actions == EmptyView {
    init(pose: MascotPose, title: LocalizedStringKey, message: LocalizedStringKey? = nil) {
        self.init(pose: pose, title: title, message: message) { EmptyView() }
    }
}

/// La même chose dans une carte, au milieu d'un écran qui montre autre chose.
struct FadioEmptyCard<Actions: View>: View {
    private let pose: MascotPose
    private let title: LocalizedStringKey
    private let message: LocalizedStringKey?
    private let actions: Actions

    init(pose: MascotPose, title: LocalizedStringKey, message: LocalizedStringKey? = nil, @ViewBuilder actions: () -> Actions) {
        self.pose = pose
        self.title = title
        self.message = message
        self.actions = actions()
    }

    var body: some View {
        FadioCard {
            VStack(spacing: FadioSpacing.s) {
                VStack(spacing: FadioSpacing.s) {
                    MascotView(pose: pose, size: 96)
                    Text(title)
                        .font(.headline)
                        .foregroundStyle(Color.fadioInk)
                        .fixedSize(horizontal: false, vertical: true)
                    if let message {
                        Text(message)
                            .font(.subheadline)
                            .foregroundStyle(Color.fadioInk2)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .multilineTextAlignment(.center)
                .accessibilityElement(children: .combine)
                actions
            }
            .frame(maxWidth: .infinity)
        }
    }
}

extension FadioEmptyCard where Actions == EmptyView {
    init(pose: MascotPose, title: LocalizedStringKey, message: LocalizedStringKey? = nil) {
        self.init(pose: pose, title: title, message: message) { EmptyView() }
    }
}

/// Une ligne à l'intérieur d'une carte déjà titrée.
struct FadioEmptyLine: View {
    let pose: MascotPose
    let text: LocalizedStringKey

    init(_ text: LocalizedStringKey, pose: MascotPose) {
        self.text = text
        self.pose = pose
    }

    var body: some View {
        HStack(spacing: FadioSpacing.s) {
            MascotView(pose: pose, size: 48)
            Text(text)
                .font(.subheadline)
                .foregroundStyle(Color.fadioInk2)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}
