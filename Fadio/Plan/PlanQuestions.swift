import SwiftUI
import FadioFeatures

// Les questions du corps, de l'activité et du cap : une seule version, à l'inscription et dans les réglages.

/// La question et sa phrase, en haut d'un écran.
struct QuestionHeader: View {
    let title: Text
    var subtitle: LocalizedStringKey?

    init(_ title: LocalizedStringKey, subtitle: LocalizedStringKey? = nil) {
        self.title = Text(title)
        self.subtitle = subtitle
    }

    var body: some View {
        VStack(alignment: .leading, spacing: FadioSpacing.xxs) {
            title
                .font(.title.weight(.black))
                .foregroundStyle(Color.fadioInk)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
            if let subtitle {
                Text(subtitle)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Color.fadioInk2)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Une réponse à choisir : titre, précision, contour violet une fois choisie.
struct ChoiceCard: View {
    private let title: Text
    private let detail: Text?
    private let isSelected: Bool
    private let action: () -> Void
    private var checkSymbol: String { isSelected ? "checkmark.circle.fill" : "circle" }

    init(_ title: LocalizedStringKey, detail: Text? = nil, isSelected: Bool, action: @escaping () -> Void) {
        self.title = Text(title)
        self.detail = detail
        self.isSelected = isSelected
        self.action = action
    }

    var body: some View {
        Button {
            Haptics.selection()
            action()
        } label: {
            HStack(spacing: FadioSpacing.s) {
                VStack(alignment: .leading, spacing: 2) {
                    title
                        .font(.headline.weight(.heavy))
                        .foregroundStyle(Color.fadioInk)
                    if let detail {
                        detail
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(Color.fadioInk2)
                    }
                }
                .multilineTextAlignment(.leading)
                Spacer(minLength: FadioSpacing.xs)
                Image(systemName: checkSymbol)
                    .font(.title3)
                    .foregroundStyle(isSelected ? Color.fadioViolet : Color.fadioInk3)
                    .accessibilityHidden(true)
            }
            .padding(FadioSpacing.m)
            .frame(maxWidth: .infinity, minHeight: 56, alignment: .leading)
            .background {
                RoundedRectangle(cornerRadius: FadioRadius.card, style: .continuous).fill(Color.fadioSurface)
                if isSelected { RoundedRectangle(cornerRadius: FadioRadius.card, style: .continuous).fill(Color.fadioViolet.opacity(0.12)) }
            }
            .overlay {
                RoundedRectangle(cornerRadius: FadioRadius.card, style: .continuous)
                    .strokeBorder(isSelected ? Color.fadioViolet : Color.clear, lineWidth: 2)
            }
            .fadioShadow()
            .contentShape(RoundedRectangle(cornerRadius: FadioRadius.card, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? [.isSelected] : [])
    }
}

/// Un message court sous un contrôle : ce qui ne va pas, en rouge.
struct PlanMessage: View {
    private let text: Text
    init(_ key: LocalizedStringKey) { text = Text(key) }

    var body: some View {
        Label { text } icon: { Image(systemName: "exclamationmark.circle") }
            .font(.footnote.weight(.semibold))
            .foregroundStyle(Color.fadioCoralText)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Ce qu'il vaut mieux savoir, sans rien bloquer.
struct PlanAdvice: View {
    private let text: Text
    init(_ key: LocalizedStringKey) { text = Text(key) }

    var body: some View {
        Label { text } icon: { Image(systemName: "info.circle") }
            .font(.footnote.weight(.semibold))
            .foregroundStyle(Color.fadioAmberText)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Un garde-fou : l'encadré jaune dit pourquoi, le bouton donne la sortie.
struct PlanGuard: View {
    let title: LocalizedStringKey
    let detail: Text
    let button: Text
    let action: () -> Void

    var body: some View {
        VStack(spacing: FadioSpacing.s) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.subheadline.weight(.heavy))
                detail.font(.subheadline.weight(.medium))
            }
            .foregroundStyle(Color.fadioInk)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(FadioSpacing.m)
            .background(Color.fadioAmber.opacity(0.25), in: RoundedRectangle(cornerRadius: FadioRadius.card, style: .continuous))
            .accessibilityElement(children: .combine)
            Button {
                Haptics.selection()
                action()
            } label: { button }
                .buttonStyle(.fadioSecondaryWide)
        }
    }
}

// MARK: Questions

struct GoalQuestion: View {
    @Binding var goal: GoalType?

    var body: some View {
        VStack(spacing: FadioSpacing.s) {
            ForEach([GoalType.lose, .maintain, .gain], id: \.self) { type in
                ChoiceCard(type.questionTitleKey, detail: Text(type.questionDetailKey), isSelected: goal == type) { goal = type }
            }
        }
    }
}

struct SexQuestion: View {
    @Binding var sex: Sex?

    var body: some View {
        VStack(spacing: FadioSpacing.s) {
            ChoiceCard("sex.female", isSelected: sex == .female) { sex = .female }
            ChoiceCard("sex.male", isSelected: sex == .male) { sex = .male }
            ChoiceCard("sex.other", detail: Text("plan.sex.other.detail"), isSelected: sex == .other) { sex = .other }
        }
    }
}

struct JobQuestion: View {
    @Binding var job: ActivityLevel?

    var body: some View {
        VStack(spacing: FadioSpacing.s) {
            ForEach(ActivityLevel.allCases, id: \.self) { level in
                ChoiceCard(level.titleKey, detail: Text(level.exampleKey), isSelected: job == level) { job = level }
            }
        }
    }
}

/// La roue de la date de naissance. Rien n'est enregistré tant qu'elle n'a pas tourné.
struct BirthDateWheel: View {
    @Binding var birthDate: DayKey?
    let today: DayKey

    /// Un jour de naissance n'a pas de fuseau : la roue et la lecture restent toutes deux en temps universel.
    private static let utc = TimeZone(identifier: "UTC") ?? .current

    private var range: ClosedRange<Date> {
        let days = PlanRules.birthDateRange(today: today)
        return days.lowerBound.settingsDate(in: Self.utc)...days.upperBound.settingsDate(in: Self.utc)
    }

    private var selection: Binding<Date> {
        Binding(
            get: { (birthDate ?? DayKey("2000-01-01") ?? today).settingsDate(in: Self.utc) },
            set: { birthDate = DayKey(date: $0, timeZone: Self.utc) }
        )
    }

    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = Self.utc
        calendar.locale = .current
        return calendar
    }

    var body: some View {
        VStack(spacing: FadioSpacing.xs) {
            FadioCard(padding: FadioSpacing.s) {
                DatePicker("onboarding.body.birthDate", selection: selection, in: range, displayedComponents: .date)
                    .datePickerStyle(.wheel)
                    .labelsHidden()
                    .environment(\.timeZone, Self.utc)
                    .environment(\.calendar, calendar)
                    .frame(maxWidth: .infinity)
            }
            if birthDate == nil {
                Text("plan.birthDate.hint")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Color.fadioInk2)
            }
        }
    }
}

/// Le poids visé : la roulette, et l'encadré quand il est trop bas ou du mauvais côté.
struct TargetWheel: View {
    let goal: GoalType
    let currentKg: Double?
    let heightCm: Double?
    @Binding var target: Double?

    private var start: Double {
        guard let currentKg else { return 70 }
        return PlanRules.startingTargetKg(goal: goal, currentKg: currentKg, heightCm: heightCm)
    }

    private var problem: PlanRules.TargetProblem? {
        target.flatMap { PlanRules.targetProblem(goal: goal, targetKg: $0, currentKg: currentKg, heightCm: heightCm) }
    }

    var body: some View {
        VStack(spacing: FadioSpacing.s) {
            NumberWheel(spec: .weight, value: $target, start: start)
            switch problem {
            case .tooLow(let minimum):
                PlanGuard(title: "plan.target.tooLow", detail: tooLowDetail(minimum),
                          button: Text("plan.target.useMinimum \(Format.kg(minimum))")) { target = minimum }
            case .wrongSide:
                PlanMessage(goal == .lose ? "plan.target.aboveCurrent" : "plan.target.belowCurrent")
            case .outOfRange, nil:
                EmptyView()
            }
            if problem == nil, let target, PlanRules.isHighTarget(goal: goal, targetKg: target, heightCm: heightCm) {
                PlanAdvice(PlanNotice.targetHigh.messageKey)
            }
        }
        // La roulette s'ouvre sur un poids proposé, déjà posé : il reste à valider l'écran.
        .onAppear { if target == nil { target = start } }
    }

    private func tooLowDetail(_ minimum: Double) -> Text {
        Text("plan.target.tooLow.detail \(PlanText.meters(heightCm ?? 0)) \(Format.kg(minimum))")
    }
}

/// Les calories fixées à la main, jamais sous le minimum de la personne.
struct ManualCaloriesQuestion: View {
    /// Le plancher donné par le serveur ; `nil` tant qu'on ne le connaît pas.
    let minimum: Double?
    @Binding var kcal: Double?

    var body: some View {
        VStack(spacing: FadioSpacing.s) {
            NumberWheel(spec: .calories, value: $kcal, start: max(2_000, minimum ?? 0))
            if let kcal, let minimum, kcal < minimum {
                CaloriesGuard(minimum: minimum) { self.kcal = minimum }
            }
        }
    }
}

struct CaloriesGuard: View {
    let minimum: Double
    let action: () -> Void

    var body: some View {
        let value = String(localized: "settings.kcal \(Format.whole(minimum))")
        PlanGuard(title: "plan.calories.tooLow", detail: Text("plan.calories.tooLow.detail \(value)"),
                  button: Text("plan.target.useMinimum \(value)"), action: action)
    }
}

/// Les rythmes possibles, chacun avec son apport et sa date.
struct PaceCards: View {
    let paces: PaceOffersModel
    @Binding var weeklyKg: Double?
    let targetKg: Double?
    let today: DayKey
    let retry: () async -> Void
    let onMaintain: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: FadioSpacing.s) {
            ForEach(paces.offers) { offer in
                ChoiceCard(PlanText.paceTitle(offer.weeklyKg), detail: detail(offer), isSelected: weeklyKg == offer.weeklyKg) {
                    weeklyKg = offer.weeklyKg
                }
            }
            switch paces.state {
            case .idle:
                EmptyView()
            case .loading:
                if paces.offers.isEmpty { PlanComputing() }
            case .failed(let error):
                PlanFailure(error: error, retry: retry)
            case .loaded:
                if paces.offers.isEmpty {
                    PlanGuard(title: "plan.pace.none", detail: Text(noneKey), button: Text("plan.maintainInstead"), action: onMaintain)
                } else if paces.hidesTooFast {
                    Text("plan.pace.noFaster")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(Color.fadioInk2)
                }
            }
        }
        .opacity(paces.state == .loading && !paces.offers.isEmpty ? 0.5 : 1)
        .animation(.default, value: paces.state)
    }

    private var noneKey: LocalizedStringKey {
        paces.hidesTooFast ? "plan.pace.none.detail" : (paces.problem ?? .other).messageKey
    }

    private func detail(_ offer: PaceOffer) -> Text {
        let first = String(localized: "plan.pace.detail \(Format.weeklyKg(offer.weeklyKg)) \(Format.whole(offer.kcalIn))")
        guard let day = offer.arrival, let targetKg else { return Text(verbatim: first) }
        let second = String(localized: "plan.pace.arrival \(Format.kg(targetKg)) \(PlanText.day(day, today: today))")
        return Text(verbatim: "\(first)\n\(second)")
    }
}

/// « Calcul de ton plan… »
struct PlanComputing: View {
    var body: some View {
        HStack(spacing: FadioSpacing.xs) {
            ProgressView()
            Text("onboarding.plan.computing").foregroundStyle(Color.fadioInk2)
        }
        .frame(minHeight: 44)
        .accessibilityElement(children: .combine)
    }
}

struct PlanFailure: View {
    let error: APIError
    let retry: () async -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: FadioSpacing.xs) {
            Text(verbatim: error.userMessage)
                .foregroundStyle(Color.fadioInk)
                .fixedSize(horizontal: false, vertical: true)
            Button("action.retry") { Task { await retry() } }
                .buttonStyle(.fadioSecondary)
        }
    }
}
