import SwiftUI
import FadioFeatures

/// Une ligne de réglage qui ouvre la même question qu'à l'inscription, dans une feuille.
/// Le choix ne compte qu'une fois validé : fermer la feuille ne change rien.
struct QuestionRow<Value: Equatable, Content: View>: View {
    let title: LocalizedStringKey
    /// La réponse actuelle ; `nil` s'affiche « À renseigner ».
    let answer: String?
    let question: LocalizedStringKey
    var subtitle: LocalizedStringKey?
    @Binding var value: Value
    var isValid: (Value) -> Bool = { _ in true }
    @ViewBuilder let content: (Binding<Value>) -> Content
    @State private var isOpen = false

    var body: some View {
        Button {
            isOpen = true
        } label: {
            HStack(spacing: FadioSpacing.xs) {
                Text(title).foregroundStyle(Color.fadioInk)
                Spacer(minLength: FadioSpacing.xs)
                Group {
                    if let answer { Text(verbatim: answer) } else { Text("plan.toFill") }
                }
                .fontWeight(.semibold)
                .foregroundStyle(Color.fadioVioletText)
                .multilineTextAlignment(.trailing)
                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Color.fadioInk3)
                    .accessibilityHidden(true)
            }
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        .sheet(isPresented: $isOpen) {
            QuestionSheet(question: question, subtitle: subtitle, initial: value, isValid: isValid, content: content) { value = $0 }
                .fontDesign(.rounded)
        }
    }
}

private struct QuestionSheet<Value: Equatable, Content: View>: View {
    let question: LocalizedStringKey
    let subtitle: LocalizedStringKey?
    let isValid: (Value) -> Bool
    let content: (Binding<Value>) -> Content
    let save: (Value) -> Void
    @State private var draft: Value
    @Environment(\.dismiss) private var dismiss

    init(question: LocalizedStringKey, subtitle: LocalizedStringKey?, initial: Value, isValid: @escaping (Value) -> Bool,
         content: @escaping (Binding<Value>) -> Content, save: @escaping (Value) -> Void) {
        self.question = question
        self.subtitle = subtitle
        self.isValid = isValid
        self.content = content
        self.save = save
        _draft = State(initialValue: initial)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: FadioSpacing.m) {
                    QuestionHeader(question, subtitle: subtitle)
                    content($draft)
                }
                .padding(FadioSpacing.l)
            }
            .scrollBounceBehavior(.basedOnSize)
            .background(Color.fadioBackground.ignoresSafeArea())
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("action.cancel") { dismiss() } }
            }
            .safeAreaInset(edge: .bottom) {
                Button("action.done") {
                    Haptics.selection()
                    save(draft)
                    dismiss()
                }
                .buttonStyle(.fadioPrimary)
                .disabled(!isValid(draft))
                .padding(.horizontal, FadioSpacing.l)
                .padding(.vertical, FadioSpacing.xs)
                .background(Color.fadioBackground)
            }
        }
        .tint(Color.fadioViolet)
    }
}

/// Sexe, date de naissance, taille et poids : les mêmes lignes dans « Objectif et plan » et dans le profil.
struct BodyQuestionRows: View {
    @Binding var sex: Sex?
    @Binding var birthDate: DayKey?
    @Binding var heightCm: Double?
    @Binding var weightKg: Double?
    /// Le poids suit la dernière pesée : il s'affiche, mais se change en se pesant.
    let weightFollowsJournal: Bool
    let today: DayKey

    var body: some View {
        QuestionRow(title: "onboarding.body.sex", answer: sex.map { PlanText.sex($0) }, question: "onboarding.sex.title",
                    subtitle: "onboarding.sex.subtitle", value: $sex, isValid: { $0 != nil }) { SexQuestion(sex: $0) }
        QuestionRow(title: "onboarding.body.birthDate", answer: birthDate.map { PlanText.fullDay($0) }, question: "onboarding.birthDate.title",
                    value: $birthDate, isValid: { $0 != nil }) { BirthDateWheel(birthDate: $0, today: today) }
        QuestionRow(title: "onboarding.body.height", answer: heightCm.map { Format.cm($0) }, question: "onboarding.height.title",
                    value: $heightCm, isValid: { $0 != nil }) { NumberWheel(spec: .height, value: $0, start: WheelStart.height(sex)) }
        if weightFollowsJournal {
            VStack(alignment: .leading, spacing: FadioSpacing.xxs) {
                LabeledContent("onboarding.body.weight") { Text(verbatim: weightKg.map { Format.kg($0) } ?? "—") }
                Text("settings.profile.weightFromJournal")
                    .font(.footnote)
                    .foregroundStyle(Color.fadioInk2)
            }
            .accessibilityElement(children: .combine)
        } else {
            QuestionRow(title: "onboarding.body.weight", answer: weightKg.map { Format.kg($0) }, question: "onboarding.weight.title",
                        value: $weightKg, isValid: { $0 != nil }) { NumberWheel(spec: .weight, value: $0, start: WheelStart.weight(sex)) }
        }
    }
}

/// Le mouvement au travail et les séances.
struct ActivityQuestionRows: View {
    @Binding var job: ActivityLevel?
    @Binding var sessions: Int?

    var body: some View {
        QuestionRow(title: "onboarding.body.activity", answer: job.map { PlanText.job($0) }, question: "onboarding.job.title",
                    subtitle: "onboarding.job.subtitle", value: $job, isValid: { $0 != nil }) { JobQuestion(job: $0) }
        QuestionRow(title: "onboarding.body.trainingDays", answer: sessions.map { $0.formatted() }, question: "onboarding.sessions.title",
                    subtitle: "onboarding.sessions.subtitle", value: $sessions.asDouble, isValid: { $0 != nil }) {
            NumberWheel(spec: .sessions, value: $0, start: WheelStart.sessions)
        }
    }
}

/// Où s'ouvre une roulette quand rien n'est encore répondu.
enum WheelStart {
    static func height(_ sex: Sex?) -> Double {
        switch sex {
        case .female: 165
        case .male: 178
        default: 170
        }
    }

    static func weight(_ sex: Sex?) -> Double {
        switch sex {
        case .female: 65
        case .male: 78
        default: 70
        }
    }

    static let sessions: Double = 3
    static let steps: Double = 8_000
}

extension PlanText {
    static func sex(_ sex: Sex) -> String {
        switch sex {
        case .female: String(localized: "sex.female")
        case .male: String(localized: "sex.male")
        case .other, .unknown: String(localized: "sex.other")
        }
    }

    static func goal(_ goal: GoalType) -> String {
        switch goal {
        case .lose: String(localized: "plan.goal.lose")
        case .maintain: String(localized: "plan.goal.maintain")
        case .gain: String(localized: "plan.goal.gain")
        }
    }

    static func job(_ level: ActivityLevel) -> String {
        switch level {
        case .sedentary: String(localized: "activity.sedentary")
        case .light: String(localized: "activity.light")
        case .moderate: String(localized: "activity.moderate")
        case .active: String(localized: "activity.active")
        case .athlete: String(localized: "activity.athlete")
        }
    }

    /// Une date avec son année : « 15 juin 1998 ».
    static func fullDay(_ day: DayKey) -> String {
        let zone = TimeZone(identifier: "UTC") ?? .current
        var style = Date.FormatStyle.dateTime.day().month(.wide).year()
        style.timeZone = zone
        return day.settingsDate(in: zone).formatted(style)
    }
}
