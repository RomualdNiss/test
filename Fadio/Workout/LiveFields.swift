import SwiftUI
import UIKit
import FadioFeatures

// Les briques communes de la séance : cartes, nombres à saisir, roulette du temps, lettres des supersets.

/// Une carte de la séance ; celle à faire maintenant a un contour violet.
struct LiveCard<Content: View>: View {
    var isCurrent = false
    var spacing: CGFloat = FadioSpacing.s
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: spacing) { content }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(14)
            .foregroundStyle(Color.fadioInk)
            .background(Color.fadioSurface, in: shape)
            .overlay { if isCurrent { shape.strokeBorder(Color.fadioViolet, lineWidth: 2) } }
            .fadioShadow()
    }

    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: FadioRadius.card, style: .continuous) }
}

/// La lettre d'un exercice enchaîné avec d'autres.
struct LetterChip: View {
    let letter: String
    var size: CGFloat = 28

    var body: some View {
        Text(verbatim: letter)
            .font(.system(size: size * 0.5, weight: .heavy, design: .rounded))
            .foregroundStyle(Color.fadioVioletText)
            .frame(width: size, height: size)
            .background(Color.fadioViolet.opacity(0.16), in: RoundedRectangle(cornerRadius: size * 0.32, style: .continuous))
            .accessibilityHidden(true)
    }
}

/// La pastille d'un cardio sans dessin.
struct CardioBadge: View {
    var size: CGFloat = 52

    var body: some View {
        Image(systemName: "figure.run")
            .font(.system(size: size * 0.46, weight: .bold))
            .foregroundStyle(Color.fadioVioletText)
            .frame(width: size, height: size)
            .background(Color.fadioViolet.opacity(0.16), in: RoundedRectangle(cornerRadius: size * 0.27, style: .continuous))
            .accessibilityHidden(true)
    }
}

/// L'image d'un exercice : son dessin, sinon la pastille du cardio ou un symbole.
struct LiveExerciseThumb: View {
    let exercise: LiveExercise
    var size: CGFloat = 38

    var body: some View {
        let known = WorkoutCenter.shared.exercise(for: exercise)
        if exercise.isCardio && !ExerciseMedia.hasMedia(known) {
            CardioBadge(size: size)
        } else {
            ExerciseThumb(exercise: known, cornerRadius: size * 0.27, symbolSize: size * 0.46)
                .frame(width: size, height: size)
        }
    }
}

/// Un lien texte violet, avec une zone d'appui confortable.
struct LiveLinkStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.subheadline.weight(.bold))
            .foregroundStyle(Color.fadioVioletText)
            .frame(minHeight: 44, alignment: .leading)
            .opacity(configuration.isPressed ? 0.6 : 1)
            .contentShape(Rectangle())
    }
}

/// Un bouton discret : fond gris clair, encre.
struct LiveQuietStyle: ButtonStyle {
    var minHeight: CGFloat = 44
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.subheadline.weight(.heavy))
            .foregroundStyle(Color.fadioInk)
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .frame(maxWidth: .infinity, minHeight: minHeight)
            .padding(.horizontal, FadioSpacing.xs)
            .background(Color.fadioSurface2, in: Capsule())
            .opacity(isEnabled ? (configuration.isPressed ? 0.7 : 1) : 0.45)
            .contentShape(Capsule())
    }
}

/// Un nombre qu'on touche pour l'écrire. Il suit la valeur tant qu'on n'écrit pas autre chose.
struct LiveNumberField: View {
    let label: LocalizedStringKey
    let value: Double?
    var isWhole = false
    var placeholder = "0"
    var range: ClosedRange<Double> = 0...10_000
    /// Faux : la valeur ne part qu'une fois la saisie finie (série déjà envoyée).
    var isLive = true
    let commit: (Double?) -> Void

    @State private var text = ""
    @FocusState private var isFocused: Bool

    var body: some View {
        TextField(text: $text, prompt: Text(verbatim: placeholder)) { Text(label) }
            .keyboardType(isWhole ? .numberPad : .decimalPad)
            .monospacedDigit()
            .focused($isFocused)
            .onAppear { text = format(value) }
            .onChange(of: value) { _, new in if parsed != new { text = format(new) } }
            .onChange(of: text) { if isFocused, isLive, parsed != value { commit(parsed) } }
            .onChange(of: isFocused) { _, focused in
                if focused {
                    // Tout est sélectionné : écrire remplace l'ancienne valeur.
                    Task { UIApplication.shared.sendAction(#selector(UIResponder.selectAll(_:)), to: nil, from: nil, for: nil) }
                } else {
                    let final = parsed
                    if final != value { commit(final) }
                    text = format(final)
                }
            }
            .accessibilityLabel(Text(label))
    }

    /// Accepte la virgule comme le point ; reste dans les bornes.
    private var parsed: Double? {
        let clean = text.replacingOccurrences(of: ",", with: ".").filter { $0.isNumber || $0 == "." }
        guard let number = Double(clean) else { return nil }
        let bounded = min(range.upperBound, max(range.lowerBound, number))
        return isWhole ? bounded.rounded() : (bounded * 100).rounded() / 100
    }

    private func format(_ value: Double?) -> String {
        guard let value else { return "" }
        return value.formatted(.number.grouping(.never).precision(.fractionLength(isWhole ? 0...0 : 0...2)))
    }
}

/// Un champ avec son titre au-dessus, dans une boîte grise.
struct LiveLabeledField<Field: View>: View {
    let title: LocalizedStringKey
    @ViewBuilder let field: Field

    var body: some View {
        VStack(alignment: .leading, spacing: FadioSpacing.xxs) {
            Text(title)
                .font(.footnote.weight(.semibold))
                .foregroundStyle(Color.fadioInk2)
                .accessibilityHidden(true)
            field
                .font(.body.weight(.semibold))
                .foregroundStyle(Color.fadioInk)
                .padding(.horizontal, FadioSpacing.s)
                .frame(maxWidth: .infinity, minHeight: 46, alignment: .leading)
                .background(Color.fadioSurface2, in: RoundedRectangle(cornerRadius: FadioRadius.control, style: .continuous))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Une durée qui ouvre la roulette.
struct LiveDurationBox: View {
    let title: LocalizedStringKey
    let seconds: Double?
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Color.fadioInk2)
                Text(verbatim: WorkoutText.clock(seconds ?? 0))
                    .font(.system(size: 22, weight: .heavy, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(Color.fadioInk)
            }
            .padding(.horizontal, FadioSpacing.s)
            .frame(maxWidth: .infinity, minHeight: 62, alignment: .leading)
            .background(Color.fadioSurface2, in: RoundedRectangle(cornerRadius: FadioRadius.control, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(title))
        .accessibilityValue(Text(verbatim: WorkoutText.clock(seconds ?? 0)))
        .accessibilityAddTraits(.isButton)
    }
}

/// Une grosse valeur avec − et +, et le nombre qui s'écrit d'un appui.
struct LiveStepperBox: View {
    let title: LocalizedStringKey
    let less: LocalizedStringKey
    let more: LocalizedStringKey
    let value: Double?
    var isWhole = false
    var size: CGFloat = 40
    let step: (Int) -> Void
    let commit: (Double?) -> Void

    var body: some View {
        VStack(spacing: FadioSpacing.xs) {
            Text(title)
                .font(.footnote.weight(.semibold))
                .foregroundStyle(Color.fadioInk2)
                .accessibilityHidden(true)
            LiveNumberField(label: title, value: value, isWhole: isWhole, range: isWhole ? 0...1_000 : 0...1_000, commit: commit)
                .font(.system(size: size, weight: .heavy, design: .rounded))
                .multilineTextAlignment(.center)
                .minimumScaleFactor(0.5)
                .foregroundStyle(Color.fadioInk)
                .frame(height: size * 1.15)
            HStack(spacing: FadioSpacing.xs) {
                button("minus", label: less, delta: -1)
                button("plus", label: more, delta: 1)
            }
        }
        .padding(FadioSpacing.xs)
        .frame(maxWidth: .infinity)
        .background(Color.fadioSurface2, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    private func button(_ symbol: String, label: LocalizedStringKey, delta: Int) -> some View {
        Button {
            step(delta)
            Haptics.selection()
        } label: {
            Image(systemName: symbol)
                .font(.title3.weight(.heavy))
                .foregroundStyle(Color.fadioInk)
                .frame(maxWidth: .infinity, minHeight: 44)
                .background(Color.fadioSurface, in: Capsule())
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .buttonRepeatBehavior(.enabled)
        .accessibilityLabel(Text(label))
    }
}

// MARK: Roulette du temps

/// Heures, minutes, secondes à faire glisser, comme sur la webapp ; un appui sur le chiffre du milieu permet de l'écrire.
struct DurationWheel: View {
    @Binding var seconds: Int

    var body: some View {
        VStack(spacing: FadioSpacing.xs) {
            HStack(spacing: 0) {
                title("workout.wheel.hours")
                title("workout.wheel.minutes")
                title("workout.wheel.seconds")
            }
            HStack(spacing: 0) {
                WheelColumn(label: "workout.wheel.hours", count: 24, value: part(3_600, 24))
                separator
                WheelColumn(label: "workout.wheel.minutes", count: 60, value: part(60, 60))
                    .accessibilityIdentifier("workout.wheel.minutes")
                separator
                WheelColumn(label: "workout.wheel.seconds", count: 60, value: part(1, 60))
                    .accessibilityIdentifier("workout.wheel.seconds")
            }
            .background {
                RoundedRectangle(cornerRadius: FadioRadius.control, style: .continuous)
                    .fill(Color.fadioViolet.opacity(0.14))
                    .frame(height: WheelColumn.rowHeight)
            }
        }
    }

    private func title(_ key: LocalizedStringKey) -> some View {
        Text(key)
            .font(.footnote.weight(.semibold))
            .foregroundStyle(Color.fadioInk2)
            .frame(maxWidth: .infinity)
            .accessibilityHidden(true)
    }

    private var separator: some View {
        Text(verbatim: ":")
            .font(.system(size: 26, weight: .heavy, design: .rounded))
            .foregroundStyle(Color.fadioInk3)
            .accessibilityHidden(true)
    }

    private func part(_ unit: Int, _ count: Int) -> Binding<Int> {
        Binding(get: { (seconds / unit) % count }, set: { seconds += ($0 - (seconds / unit) % count) * unit })
    }
}

/// La roulette s'arrête toujours pile sur un chiffre.
private struct WheelSnap: ScrollTargetBehavior {
    let rowHeight: CGFloat

    func updateTarget(_ target: inout ScrollTarget, context: TargetContext) {
        target.rect.origin.y = (target.rect.origin.y / rowHeight).rounded() * rowHeight
    }
}

private struct WheelColumn: View {
    static let rowHeight: CGFloat = 48

    let label: LocalizedStringKey
    let count: Int
    @Binding var value: Int

    /// Défilement en points : la ligne `n` est au milieu quand on a défilé de `n` hauteurs de ligne.
    @State private var position: ScrollPosition
    /// La ligne au milieu, d'après le défilement réel.
    @State private var row: Int
    /// Seul le doigt change la valeur ; la mise en place à l'ouverture ne doit jamais la remettre à zéro.
    @State private var isUserScrolling = false
    @State private var isTyping = false
    @State private var text = ""
    @FocusState private var isFocused: Bool

    init(label: LocalizedStringKey, count: Int, value: Binding<Int>) {
        self.label = label
        self.count = count
        _value = value
        _position = State(initialValue: ScrollPosition(y: CGFloat(value.wrappedValue) * Self.rowHeight))
        _row = State(initialValue: value.wrappedValue)
    }

    var body: some View {
        ScrollView(.vertical) {
            VStack(spacing: 0) {
                ForEach(0..<count, id: \.self) { number in
                    Button { tap(number) } label: {
                        Text(verbatim: String(format: "%02d", number))
                            .font(.system(size: 28, weight: .heavy, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(number == value ? Color.fadioInk : Color.fadioInk3)
                            .frame(maxWidth: .infinity)
                            .frame(height: Self.rowHeight)
                            .contentShape(Rectangle())
                            .opacity(isTyping && number == value ? 0 : 1)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.vertical, Self.rowHeight)
        }
        .scrollIndicators(.hidden)
        .scrollTargetBehavior(WheelSnap(rowHeight: Self.rowHeight))
        .scrollPosition($position)
        .onScrollPhaseChange { _, phase in
            // Le geste se termine : le chiffre arrêté au milieu est le bon.
            if phase == .idle, isUserScrolling, row != value { value = row }
            isUserScrolling = phase == .tracking || phase == .interacting || phase == .decelerating
        }
        .onScrollGeometryChange(for: Int.self) { [count] geometry in
            min(count - 1, max(0, Int((geometry.contentOffset.y / Self.rowHeight).rounded())))
        } action: { _, new in
            row = new
            guard isUserScrolling, new != value else { return }
            value = new
            Haptics.selection()
        }
        .onAppear { position.scrollTo(y: CGFloat(value) * Self.rowHeight) }
        .frame(maxWidth: .infinity)
        .frame(height: Self.rowHeight * 3)
        .overlay { if isTyping { field } }
        .onChange(of: value) { _, new in
            guard row != new else { return }
            withAnimation(FadioMotion.snappy) { position.scrollTo(y: CGFloat(new) * Self.rowHeight) }
        }
        .contentShape(.accessibility, Rectangle())
        .accessibilityElement(children: isTyping ? .contain : .ignore)
        .accessibilityLabel(Text(label))
        .accessibilityValue(Text(verbatim: String(value)))
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: value = min(count - 1, value + 1)
            case .decrement: value = max(0, value - 1)
            @unknown default: break
            }
        }
    }

    private var field: some View {
        TextField(text: $text) { Text(label) }
            .keyboardType(.numberPad)
            .multilineTextAlignment(.center)
            .font(.system(size: 28, weight: .heavy, design: .rounded))
            .foregroundStyle(Color.fadioInk)
            .frame(height: Self.rowHeight)
            .focused($isFocused)
            .onAppear { isFocused = true }
            .onChange(of: isFocused) { _, focused in
                guard !focused else { return }
                if let number = Int(text) { value = min(count - 1, max(0, number)) }
                isTyping = false
            }
            .onChange(of: text) { _, new in
                // Deux chiffres suffisent toujours : la roulette suit aussitôt.
                if new.count >= 2 { isFocused = false }
            }
    }

    private func tap(_ number: Int) {
        guard number == value else {
            value = number
            Haptics.selection()
            return
        }
        text = ""
        isTyping = true
    }
}

/// La feuille de la roulette : une durée, un objectif, ou la durée de la séance.
struct DurationSheet: View {
    let title: LocalizedStringKey
    var allowsNone = false
    let save: (Double?) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var seconds: Int

    init(title: LocalizedStringKey, initial: Double?, allowsNone: Bool = false, save: @escaping (Double?) -> Void) {
        self.title = title
        self.allowsNone = allowsNone
        self.save = save
        _seconds = State(initialValue: min(86_399, max(0, Int((initial ?? 0).rounded()))))
    }

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: FadioSpacing.m) {
                Text("workout.wheel.hint")
                    .font(.subheadline)
                    .foregroundStyle(Color.fadioInk2)
                DurationWheel(seconds: $seconds)
                Button {
                    save(Double(seconds))
                    dismiss()
                } label: {
                    Text("workout.wheel.save \(WorkoutText.clock(Double(seconds)))")
                        .monospacedDigit()
                }
                .buttonStyle(.fadioPrimary)
                .disabled(seconds == 0)
                .accessibilityIdentifier("workout.wheel.save")
                if allowsNone {
                    Button("workout.wheel.none") {
                        save(nil)
                        dismiss()
                    }
                    .buttonStyle(LiveQuietStyle(minHeight: 48))
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, FadioSpacing.l)
            .background(Color.fadioSurface)
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("workout.close") { dismiss() } }
            }
        }
        .presentationDetents([.height(allowsNone ? 450 : 390), .large])
    }
}

extension View {
    /// « OK » au-dessus des claviers numériques, qui n'ont pas de touche Retour.
    func keyboardDoneButton() -> some View {
        toolbar {
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button("action.ok") { UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil) }
                    .fontWeight(.bold)
            }
        }
    }
}
