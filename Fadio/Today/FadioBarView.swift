import SwiftUI
import FadioFeatures

/// La barre Fadio : une phrase, un chiffre ou une photo. Comprise sur l'iPhone, sans attendre le réseau.
/// La dictée passe par le micro du clavier système.
struct FadioBarView: View {
    @Environment(FadioBarModel.self) private var bar
    @Environment(TodayModel.self) private var today
    @FocusState private var focused: Bool
    @ScaledMetric(relativeTo: .body) private var buttonSize = 44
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

            HStack(spacing: 8) {
                HStack(spacing: 6) {
                    Image(systemName: "sparkles")
                        .font(.body.weight(.semibold))
                        .foregroundStyle(.fadioViolet)
                        .accessibilityHidden(true)
                    TextField("bar.placeholder", text: $bar.text)
                        .focused($focused)
                        .submitLabel(.send)
                        .autocorrectionDisabled(false)
                        .onSubmit {
                            Task {
                                await bar.submit()
                                if bar.choices.isEmpty { focused = false }
                            }
                        }
                        .accessibilityHint(Text("bar.hint"))
                    if !bar.text.isEmpty {
                        Button {
                            bar.text = ""
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .foregroundStyle(.fadioInk2)
                                .frame(minWidth: 32, minHeight: 44)
                        }
                        .accessibilityLabel(Text("bar.clear"))
                    }
                }
                .padding(.horizontal, 14)
                .frame(minHeight: 48)
                .background(.fadioSurface, in: Capsule())
                .overlay(Capsule().strokeBorder(focused ? Color.fadioViolet : Color.fadioLine, lineWidth: focused ? 2 : 1))

                Button {
                    focused = false
                    bar.openCamera()
                } label: {
                    Image(systemName: "camera.fill")
                        .font(.body.weight(.semibold))
                        .frame(width: buttonSize, height: buttonSize)
                        .background(LinearGradient.fadio, in: Circle())
                        // Blanc sur le dégradé violet → corail : contraste ≥ 3:1 pour une icône (le dégradé est le même en sombre).
                        .foregroundStyle(Color.white)
                }
                .accessibilityLabel(Text("bar.camera"))
                .accessibilityHint(Text("bar.camera.hint"))
            }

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
