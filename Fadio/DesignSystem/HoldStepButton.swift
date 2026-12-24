import SwiftUI
import FadioFeatures

/// Un bouton − ou + : un appui avance d'un pas, un appui long accélère (`HoldRamp`).
/// `step` reçoit le nombre de pas à faire ; l'apparence vient du libellé.
struct HoldStepButton<Label: View>: View {
    private let maxMultiplier: Int
    private let step: (Int) -> Void
    private let label: Label

    @State private var hold = HoldRepeater()

    init(maxMultiplier: Int = 5, step: @escaping (Int) -> Void, @ViewBuilder label: () -> Label) {
        self.maxMultiplier = maxMultiplier
        self.step = step
        self.label = label()
    }

    var body: some View {
        // L'action du dernier rendu : pendant l'appui, elle doit lire la valeur à jour.
        let _: Void = hold.update(step)
        Button {
            hold.tap()
        } label: {
            label
        }
        .buttonStyle(HoldStepButtonStyle { pressed in
            if pressed { hold.begin(maxMultiplier: maxMultiplier) } else { hold.end() }
        })
        .onDisappear { hold.end() }
    }
}

private struct HoldStepButtonStyle: ButtonStyle {
    let onPress: (Bool) -> Void

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(configuration.isPressed ? 0.6 : 1)
            .onChange(of: configuration.isPressed) { _, pressed in onPress(pressed) }
    }
}

@MainActor
private final class HoldRepeater {
    private var step: (Int) -> Void = { _ in }
    private var task: Task<Void, Never>?
    /// L'appui long a déjà fait avancer la valeur : le relâchement ne doit pas ajouter un pas.
    private var hasRepeated = false

    nonisolated init() {}

    func update(_ step: @escaping (Int) -> Void) { self.step = step }

    /// Un appui simple, ou l'activation par VoiceOver.
    func tap() {
        guard !hasRepeated else { return }
        advance(1)
    }

    func begin(maxMultiplier: Int) {
        task?.cancel()
        hasRepeated = false
        task = Task { [weak self] in
            try? await Task.sleep(for: .seconds(HoldRamp.startDelay))
            var tick = 0
            while !Task.isCancelled, let self {
                self.hasRepeated = true
                self.advance(HoldRamp.multiplier(at: tick, limit: maxMultiplier))
                try? await Task.sleep(for: .seconds(HoldRamp.delay(after: tick)))
                tick += 1
            }
        }
    }

    func end() {
        task?.cancel()
        task = nil
        guard hasRepeated else { return }
        // L'action du bouton arrive juste après le relâchement.
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(0.15))
            guard let self, self.task == nil else { return }
            self.hasRepeated = false
        }
    }

    private func advance(_ count: Int) {
        step(count)
        Haptics.selection()
    }
}
