import SwiftUI
import FadioFeatures

/// La barre Fadio : une phrase ou un chiffre, tapés ou dictés. Comprise sur l'iPhone, sans attendre le réseau.
/// La photo a son geste rapide dans le panneau. Un seul bouton, au bout du champ : micro, envoyer ou arrêter.
struct FadioBarView: View {
    @Environment(FadioBarModel.self) private var bar
    @Environment(TodayModel.self) private var today
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.openURL) private var openURL
    @FocusState private var focused: Bool
    @State private var voice = VoiceInput()
    /// Le texte du champ avant la dictée, rendu si on l'annule.
    @State private var textBeforeVoice = ""
    @ScaledMetric(relativeTo: .body) private var buttonSize: CGFloat = 40
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        @Bindable var bar = bar
        VStack(spacing: 8) {
            if let pending = bar.pending {
                PendingBanner(text: TodayText.sent(pending.intent), symbol: TodayText.intentSymbol(pending.intent)) {
                    bar.undo()
                }
                .transition(.move(edge: .bottom).combined(with: .opacity))
            } else if let failure = voice.failure {
                VoiceFailureRow(failure: failure) {
                    if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                } dismiss: {
                    voice.clearFailure()
                }
            } else if let error = bar.error {
                Label {
                    Text(verbatim: error.userMessage)
                } icon: {
                    Image(systemName: "exclamationmark.triangle.fill")
                }
                .font(.footnote)
                .foregroundStyle(.fadioCoralText)
                .frame(maxWidth: .infinity, alignment: .leading)
            }

            if !bar.choices.isEmpty {
                ChoiceChips(options: bar.choices) { option in
                    Task { await bar.handle(option) }
                } dismiss: {
                    bar.dismissChoices()
                }
            } else if focused || (bar.text.isEmpty && !typeSize.isAccessibilitySize) {
                // Aux tailles d'accessibilité, les puces n'apparaissent qu'en écrivant : elles mangeraient l'écran.
                SuggestionChips(suggestions: bar.suggestions, slotLabel: { today.label(forSlot: $0) }) { suggestion in
                    Task { await bar.perform(suggestion) }
                }
            }

            HStack(spacing: 6) {
                if voice.isActive {
                    ListeningBars(level: voice.level, animated: !reduceMotion)
                        .accessibilityHidden(true)
                }
                TextField(voice.isActive ? "bar.voice.listening" : "bar.placeholder", text: $bar.text)
                    .focused($focused)
                    .submitLabel(.send)
                    .autocorrectionDisabled(false)
                    .onSubmit(send)
                    .accessibilityHint(Text("bar.hint"))
                if voice.isActive {
                    Button {
                        voice.cancel()
                        bar.text = textBeforeVoice
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(.fadioInk2)
                            .frame(minWidth: 32, minHeight: 44)
                    }
                    .accessibilityLabel(Text("bar.voice.cancel"))
                } else if !bar.text.isEmpty {
                    Button {
                        bar.text = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(.fadioInk2)
                            .frame(minWidth: 32, minHeight: 44)
                    }
                    .accessibilityLabel(Text("bar.clear"))
                }
                BarButton(role: buttonRole, level: voice.level, size: buttonSize, animated: !reduceMotion, action: buttonTapped)
            }
            .padding(.leading, 16)
            .padding([.trailing, .vertical], 2)
            .frame(minHeight: 48)
            .background(.fadioSurface, in: Capsule())
            .overlay(Capsule().strokeBorder(focused || voice.isActive ? Color.fadioViolet : Color.fadioLine,
                                            lineWidth: focused || voice.isActive ? 2 : 1))

            if focused, !bar.text.isEmpty, bar.preview != .empty {
                Label {
                    Text(verbatim: TodayText.intent(bar.preview))
                } icon: {
                    Image(systemName: TodayText.intentSymbol(bar.preview))
                }
                .font(.footnote)
                .foregroundStyle(.fadioInk2)
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityLabel(Text("bar.preview \(TodayText.intent(bar.preview))"))
            }
        }
        .animation(reduceMotion ? nil : .snappy, value: bar.pending)
        .animation(reduceMotion ? nil : .snappy, value: voice.phase)
        // La transcription arrive en direct dans le champ ; une fois la dictée finie, le texte reste
        // modifiable et part avec la touche Envoyer, comme un texte tapé.
        .onChange(of: voice.transcript) { _, text in
            guard voice.isActive, !text.isEmpty else { return }
            bar.text = text
        }
        .onChange(of: voice.phase) { old, new in
            guard new == .idle, old != .idle, !voice.transcript.isEmpty else { return }
            focused = true
        }
        .onChange(of: scenePhase) { _, phase in
            if phase != .active { voice.finish() }
        }
        .onDisappear { voice.cancel() }
        .sensoryFeedback(.success, trigger: bar.lastSent)
        // Avec VoiceOver, 4 s ne suffisent pas pour trouver « Annuler » : on laisse 10 s et on annonce l'action.
        .onAppear { bar.undoWindow = voiceOver ? 10 : 4 }
        .onChange(of: voiceOver) { _, on in bar.undoWindow = on ? 10 : 4 }
        .onChange(of: bar.pending?.id) { _, id in
            guard voiceOver, id != nil, let pending = bar.pending else { return }
            AccessibilityNotification.Announcement(String(localized: "bar.a11y.pending \(TodayText.sent(pending.intent))")).post()
        }
    }
}

extension FadioBarView {
    /// Le bouton suit le moment : dicter quand le champ est vide, envoyer dès qu'il y a du texte, arrêter pendant l'écoute.
    private var buttonRole: BarButton.Role {
        switch voice.phase {
        case .listening: return .stop
        case .starting, .finishing: return .waiting
        case .idle:
            let isBlank = bar.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            return isBlank ? .dictate : .send
        }
    }

    private func buttonTapped() {
        switch buttonRole {
        case .stop: voice.finish()
        case .send: send()
        case .waiting: break
        case .dictate:
            Haptics.tap()
            focused = false
            bar.dismissChoices()
            textBeforeVoice = bar.text
            Task { await voice.start() }
        }
    }

    /// La touche Envoyer du clavier et la flèche font la même chose.
    private func send() {
        Task {
            await bar.submit()
            if bar.choices.isEmpty { focused = false }
        }
    }
}

/// « 500 ml d'eau · Annuler », le temps de se raviser.
private struct PendingBanner: View {
    let text: String
    let symbol: String
    let undo: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: symbol)
                .foregroundStyle(.fadioSkyText)
                .accessibilityHidden(true)
            Text(verbatim: text)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.fadioInk)
                .frame(maxWidth: .infinity, alignment: .leading)
            Button("bar.undo") {
                Haptics.warning()
                undo()
            }
            .font(.subheadline.weight(.heavy))
            .foregroundStyle(.fadioVioletText)
            .frame(minWidth: 44, minHeight: 44)
        }
        .padding(.horizontal, 14)
        .background(.fadioSurface, in: Capsule())
        .fadioShadow(0.8)
        .accessibilityElement(children: .contain)
    }
}

private struct SuggestionChips: View {
    let suggestions: [BarSuggestion]
    let slotLabel: (String) -> String?
    let action: (BarSuggestion) -> Void

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(suggestions, id: \.self) { suggestion in
                    Button {
                        action(suggestion)
                    } label: {
                        Label {
                            Text(verbatim: TodayText.suggestion(suggestion, slotLabel: slotLabel))
                        } icon: {
                            Image(systemName: TodayText.suggestionSymbol(suggestion))
                        }
                        .font(.footnote.weight(.semibold))
                        .padding(.horizontal, 12)
                        .frame(minHeight: 36)
                        .background(.fadioSurface2, in: Capsule())
                        .foregroundStyle(.fadioInk)
                    }
                    .buttonStyle(.plain)
                    .contentShape(Capsule())
                    .frame(minHeight: 44)
                }
            }
        }
    }
}

private struct ChoiceChips: View {
    let options: [BarIntent]
    let pick: (BarIntent) -> Void
    let dismiss: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("bar.choose")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(.fadioInk2)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(options, id: \.self) { option in
                        Button {
                            pick(option)
                        } label: {
                            Label {
                                Text(verbatim: TodayText.intent(option))
                            } icon: {
                                Image(systemName: TodayText.intentSymbol(option))
                            }
                            .font(.footnote.weight(.semibold))
                            .padding(.horizontal, 12)
                            .frame(minHeight: 44)
                            .background(Color.fadioViolet.opacity(0.15), in: Capsule())
                            .foregroundStyle(.fadioVioletText)
                        }
                        .buttonStyle(.plain)
                    }
                    Button("action.cancel", action: dismiss)
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(.fadioInk2)
                        .frame(minWidth: 44, minHeight: 44)
                }
            }
        }
    }
}

/// Le bouton au bout du champ, violet plein : micro, flèche d'envoi, ou carré pour arrêter la dictée.
/// Pendant l'écoute, il respire avec la voix.
private struct BarButton: View {
    enum Role: Equatable { case dictate, send, stop, waiting }

    let role: Role
    let level: Double
    let size: CGFloat
    let animated: Bool
    let action: () -> Void

    private var symbol: String {
        switch role {
        case .dictate: return "mic.fill"
        case .send: return "arrow.up"
        case .stop: return "stop.fill"
        case .waiting: return "ellipsis"
        }
    }

    private var label: LocalizedStringKey {
        switch role {
        case .send: return "bar.send"
        case .stop: return "bar.voice.stop"
        case .dictate, .waiting: return "bar.voice.start"
        }
    }

    private var hint: LocalizedStringKey {
        switch role {
        case .send: return "bar.send.hint"
        case .stop: return "bar.voice.stop.hint"
        case .dictate, .waiting: return "bar.voice.start.hint"
        }
    }

    var body: some View {
        Button(action: action) {
            ZStack {
                if role == .stop {
                    Circle()
                        .fill(Color.fadioViolet.opacity(0.22))
                        .scaleEffect(animated ? 1 + 0.25 * level : 1.1)
                        .animation(.easeOut(duration: 0.12), value: level)
                }
                Image(systemName: symbol)
                    .font(.body.weight(.bold))
                    .contentTransition(.symbolEffect(.replace))
                    .frame(width: size, height: size)
                    .background(Color.fadioVioletFill, in: Circle())
                    // Blanc sur le violet plein : contraste ≥ 3:1 pour une icône, en clair comme en sombre.
                    .foregroundStyle(Color.white)
            }
            .frame(width: size, height: size)
            // Dessiné à 40 pt dans le champ, mais toujours 44 pt sous le doigt.
            .padding(2)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(role == .waiting)
        .accessibilityLabel(Text(label))
        .accessibilityHint(Text(hint))
    }
}

/// Quatre barres qui suivent la voix pendant l'écoute.
private struct ListeningBars: View {
    let level: Double
    let animated: Bool
    private let weights: [Double] = [0.55, 1, 0.75, 0.4]

    var body: some View {
        HStack(alignment: .center, spacing: 2) {
            ForEach(weights.indices, id: \.self) { index in
                Capsule()
                    .fill(Color.fadioViolet)
                    .frame(width: 3, height: 5 + 13 * (animated ? level * weights[index] : 0.5))
            }
        }
        .frame(width: 20, height: 20)
        .animation(animated ? .easeOut(duration: 0.12) : nil, value: level)
    }
}

/// Ce qui empêche la dictée, et ce qu'on peut y faire.
private struct VoiceFailureRow: View {
    let failure: VoiceInput.Failure
    let openSettings: () -> Void
    let dismiss: () -> Void

    private var message: LocalizedStringKey {
        switch failure {
        case .denied: return "bar.voice.denied"
        case .unavailable: return "bar.voice.unavailable"
        case .interrupted: return "bar.voice.interrupted"
        case .nothingHeard: return "bar.voice.nothingHeard"
        }
    }

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Label {
                Text(message)
            } icon: {
                Image(systemName: "mic.slash.fill")
            }
            .font(.footnote)
            .foregroundStyle(.fadioInk2)
            .frame(maxWidth: .infinity, alignment: .leading)
            if failure == .denied {
                Button("bar.voice.openSettings", action: openSettings)
                    .font(.footnote.weight(.semibold))
            }
            Button(action: dismiss) {
                Image(systemName: "xmark")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.fadioInk3)
                    .frame(minWidth: 32, minHeight: 32)
            }
            .accessibilityLabel(Text("bar.voice.dismiss"))
        }
    }
}
