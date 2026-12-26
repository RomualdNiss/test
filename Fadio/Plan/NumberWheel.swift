import SwiftUI
import FadioFeatures

/// Une grande roulette pour un nombre, avec « Écrire au clavier » en dessous. La même à l'inscription et dans
/// les réglages. `value` reste `nil` tant que rien n'a été choisi : la roulette s'ouvre sur `start`.
struct NumberWheel: View {
    struct Spec {
        let range: ClosedRange<Double>
        var step: Double = 1
        /// Deux roues : l'entier à gauche, le dixième à droite.
        var hasTenths = false
        let unit: LocalizedStringKey
        let label: LocalizedStringKey
        var allowsKeyboard = true

        static let height = Spec(range: Double(PlanRules.heightRange.lowerBound)...Double(PlanRules.heightRange.upperBound),
                                 unit: "settings.unit.cm", label: "onboarding.body.height")
        static let weight = Spec(range: PlanRules.weightRange, hasTenths: true, unit: "settings.unit.kg", label: "onboarding.body.weight")
        static let sessions = Spec(range: Double(PlanRules.sessionsRange.lowerBound)...Double(PlanRules.sessionsRange.upperBound),
                                   unit: "wheel.sessions", label: "onboarding.body.trainingDays", allowsKeyboard: false)
        static let steps = Spec(range: Double(PlanRules.stepRange.lowerBound)...Double(PlanRules.stepRange.upperBound), step: 500,
                                unit: "wheel.steps", label: "onboarding.goal.steps")
        static let calories = Spec(range: GoalPlanEditorModel.kcalRange, step: 50, unit: "wheel.kcal", label: "settings.goalPlan.manualKcal")
    }

    let spec: Spec
    @Binding var value: Double?
    let start: Double
    /// Prévient quand on passe au clavier (l'inscription ne propose alors plus la valeur de départ).
    var onTypingChanged: (Bool) -> Void = { _ in }

    @State private var isTyping = false
    @State private var text = ""
    @FocusState private var isFocused: Bool

    var body: some View {
        VStack(spacing: FadioSpacing.xs) {
            FadioCard(padding: FadioSpacing.s) {
                if isTyping { field } else { wheel }
            }
            if isTyping, value == nil, !text.isEmpty {
                PlanMessage("wheel.outOfRange \(written(spec.range.lowerBound)) \(written(spec.range.upperBound))")
            }
            if spec.allowsKeyboard {
                Button(isTyping ? LocalizedStringKey("wheel.useWheel") : "wheel.type", action: toggleTyping)
                    .font(.subheadline.weight(.heavy))
                    .foregroundStyle(Color.fadioVioletText)
                    .frame(minHeight: 44)
            }
        }
    }

    // MARK: Roulette

    private var wheel: some View {
        HStack(spacing: 0) {
            if spec.hasTenths { tenthsWheels } else { wholeWheel }
            Text(spec.unit)
                .font(.title3.weight(.heavy))
                .foregroundStyle(Color.fadioInk)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .frame(maxWidth: spec.hasTenths ? 72 : 120)
                .accessibilityHidden(true)
        }
        .frame(height: 200)
        .background {
            RoundedRectangle(cornerRadius: FadioRadius.control, style: .continuous)
                .fill(Color.fadioViolet.opacity(0.12))
                .frame(height: 40)
        }
    }

    private var tenths: TenthsWheel { TenthsWheel(value: value ?? start, range: spec.range) }

    @ViewBuilder
    private var tenthsWheels: some View {
        Picker(spec.label, selection: Binding(
            get: { tenths.wholeIndex },
            set: { index in
                var wheel = tenths
                wheel.select(wholeIndex: index)
                value = min(wheel.value, spec.range.upperBound)
            }
        )) {
            ForEach(Array(tenths.wholes.enumerated()), id: \.offset) { index, whole in
                row(Text(whole, format: .number)).tag(index)
            }
        }
        .pickerStyle(.wheel)
        .frame(maxWidth: .infinity)
        Picker("wheel.tenths", selection: Binding(
            get: { tenths.tenth },
            set: { tenth in
                var wheel = tenths
                wheel.select(tenth: tenth)
                value = min(wheel.value, spec.range.upperBound)
            }
        )) {
            ForEach(0..<10, id: \.self) { tenth in
                row(Text(verbatim: "\(Locale.current.decimalSeparator ?? ",")\(tenth)")).tag(tenth)
            }
        }
        .pickerStyle(.wheel)
        .frame(maxWidth: .infinity)
    }

    private var wholeWheel: some View {
        Picker(spec.label, selection: Binding(
            get: { Int((value ?? start).rounded()) },
            set: { value = Double($0) }
        )) {
            ForEach(wholeValues, id: \.self) { whole in
                row(Text(whole, format: .number)).tag(whole)
            }
        }
        .pickerStyle(.wheel)
        .frame(maxWidth: .infinity)
    }

    /// Le pas de la roulette, plus la valeur actuelle si elle tombe entre deux crans (7 430 pas de Santé).
    private var wholeValues: [Int] {
        var values = stride(from: spec.range.lowerBound, through: spec.range.upperBound, by: spec.step).map { Int($0) }
        let current = Int((value ?? start).rounded())
        if !values.contains(current) {
            values.append(current)
            values.sort()
        }
        return values
    }

    private func row(_ text: Text) -> some View {
        text
            .font(.title2.weight(.heavy))
            .monospacedDigit()
            .foregroundStyle(Color.fadioInk)
    }

    // MARK: Clavier

    private var field: some View {
        HStack(spacing: FadioSpacing.s) {
            TextField(spec.label, text: $text, prompt: Text(verbatim: written(value ?? start)))
                .keyboardType(spec.hasTenths ? .decimalPad : .numberPad)
                .multilineTextAlignment(.trailing)
                .font(.system(.largeTitle, design: .rounded).weight(.black))
                .monospacedDigit()
                .focused($isFocused)
                .onChange(of: text) { _, typed in value = read(typed) }
            Text(spec.unit)
                .font(.title3.weight(.heavy))
                .foregroundStyle(Color.fadioInk2)
                .accessibilityHidden(true)
        }
        .frame(minHeight: 96)
        .padding(.horizontal, FadioSpacing.m)
    }

    private func read(_ typed: String) -> Double? {
        if spec.hasTenths { return TypedNumber.tenths(typed, in: spec.range) }
        return TypedNumber.whole(typed, in: Int(spec.range.lowerBound)...Int(spec.range.upperBound)).map(Double.init)
    }

    private func written(_ number: Double) -> String {
        number.formatted(.number.precision(.fractionLength(spec.hasTenths ? 0...1 : 0...0)))
    }

    private func toggleTyping() {
        Haptics.selection()
        if isTyping {
            isFocused = false
        } else {
            text = value.map { $0.formatted(.number.grouping(.never).precision(.fractionLength(0...1))) } ?? ""
        }
        isTyping.toggle()
        onTypingChanged(isTyping)
        if isTyping { Task { isFocused = true } }
    }
}

extension Binding where Value == Int? {
    /// Pour la roulette, qui parle en décimaux.
    var asDouble: Binding<Double?> {
        Binding<Double?>(get: { wrappedValue.map(Double.init) }, set: { wrappedValue = $0.map { Int($0.rounded()) } })
    }
}

extension Binding where Value == Int {
    /// Même chose pour un nombre toujours connu : effacer le champ ne l'efface pas.
    var asDouble: Binding<Double?> {
        Binding<Double?>(get: { Double(wrappedValue) }, set: { if let value = $0 { wrappedValue = Int(value.rounded()) } })
    }
}

extension Binding where Value == Double {
    var asOptional: Binding<Double?> {
        Binding<Double?>(get: { wrappedValue }, set: { if let value = $0 { wrappedValue = value } })
    }
}
