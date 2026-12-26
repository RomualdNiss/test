import SwiftUI
import FadioFeatures

/// Le plan d'un coup d'œil : l'apport, d'où il vient, les macros et la date. Le même à la fin de
/// l'inscription (détail ouvert) et en haut des réglages (détail replié derrière « Voir le calcul »).
struct PlanSummary: View {
    let preview: GoalPlanPreview
    let goal: GoalType
    let targetKg: Double?
    let today: DayKey
    var foldsDetails = false
    @State private var showsDetails = false
    private var foldSymbol: String { showsDetails ? "chevron.up" : "chevron.down" }

    var body: some View {
        VStack(alignment: .leading, spacing: FadioSpacing.s) {
            if let kcal = preview.kcalIn { hero(kcal) }
            if foldsDetails {
                if breakdown?.lines.isEmpty == false {
                    Button {
                        Haptics.selection()
                        withAnimation(FadioMotion.snappy) { showsDetails.toggle() }
                    } label: {
                        Label(showsDetails ? LocalizedStringKey("plan.details.hide") : "plan.details.show",
                              systemImage: foldSymbol)
                            .font(.subheadline.weight(.heavy))
                            .foregroundStyle(Color.fadioVioletText)
                            .frame(minHeight: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
                if showsDetails { details }
            } else {
                details
            }
            macros
            ForEach(preview.notices, id: \.self) { notice in
                Label { Text(notice.messageKey) } icon: { Image(systemName: "info.circle") }
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Color.fadioAmberText)
            }
            footer
                .font(.footnote.weight(.medium))
                .foregroundStyle(Color.fadioInk2)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func hero(_ kcal: Double) -> some View {
        FadioCard(style: .tinted(.fadioViolet), spacing: 0) {
            Text("plan.intake")
                .font(.subheadline.weight(.bold))
                .foregroundStyle(Color.fadioInk2)
            Text("settings.kcal \(Format.whole(kcal))")
                .font(.system(.largeTitle, design: .rounded).weight(.black))
                .monospacedDigit()
                .foregroundStyle(Color.fadioInk)
                .contentTransition(.numericText())
        }
        .accessibilityElement(children: .combine)
    }

    // MARK: Le calcul

    private var breakdown: PlanBreakdown? { PlanBreakdown(preview.plan) }

    @ViewBuilder
    private var details: some View {
        if let breakdown, !breakdown.lines.isEmpty {
            FadioCard(spacing: FadioSpacing.xs) {
                ForEach(Array(breakdown.lines.enumerated()), id: \.offset) { index, line in
                    row(PlanText.term(line.term), index == 0 ? Format.whole(line.kcal) : PlanText.signed(line.kcal))
                }
                Divider().overlay(Color.fadioLine)
                row(Text("plan.line.spent"), Format.whole(breakdown.spent), isTotal: true)
                if abs(breakdown.gap) >= 5 {
                    row(gapTitle(breakdown), PlanText.signed(breakdown.gap))
                }
            }
        }
    }

    private func gapTitle(_ breakdown: PlanBreakdown) -> Text {
        guard goal != .maintain, let weekly = breakdown.weeklyKg, weekly >= 0.05 else { return Text("plan.line.gap") }
        let pace = Format.weeklyKg(weekly)
        return breakdown.gap < 0 ? Text("plan.line.lose \(pace)") : Text("plan.line.gain \(pace)")
    }

    private func row(_ title: Text, _ value: String, isTotal: Bool = false) -> some View {
        HStack(alignment: .firstTextBaseline) {
            title
                .foregroundStyle(isTotal ? Color.fadioInk : Color.fadioInk2)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: FadioSpacing.xs)
            Text(verbatim: value)
                .fontWeight(.heavy)
                .monospacedDigit()
                .foregroundStyle(Color.fadioInk)
        }
        .font(.subheadline.weight(isTotal ? .heavy : .medium))
        .accessibilityElement(children: .combine)
    }

    // MARK: Macros et date

    @ViewBuilder
    private var macros: some View {
        if let targets = preview.plan?.settingsPatch {
            HStack(spacing: FadioSpacing.xs) {
                macro("plan.protein", targets.proteinGoal, .protein)
                macro("plan.carbs", targets.carbsGoal, .carbs)
                macro("plan.fat", targets.fatGoal, .fat)
            }
        }
    }

    @ViewBuilder
    private func macro(_ title: LocalizedStringKey, _ grams: Double?, _ kind: MacroKind) -> some View {
        if let grams {
            VStack(spacing: 2) {
                Text(verbatim: Format.grams(grams))
                    .font(.headline.weight(.black))
                    .monospacedDigit()
                    .foregroundStyle(Color.fadioInk)
                Text(title)
                    .font(.caption.weight(.bold))
                    .foregroundStyle(kind.text)
            }
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .frame(maxWidth: .infinity)
            .padding(.vertical, FadioSpacing.s)
            .background(Color.fadioSurface, in: RoundedRectangle(cornerRadius: FadioRadius.card, style: .continuous))
            .fadioShadow()
            .accessibilityElement(children: .combine)
        }
    }

    private var footer: Text {
        if goal != .maintain, let targetKg, let day = preview.arrival {
            return Text("plan.footer.arrival \(Format.kg(targetKg)) \(PlanText.day(day, today: today))")
        }
        return Text("plan.footer")
    }
}

/// Ce qui bloque un plan, en clair.
struct PlanProblems: View {
    let problems: [PlanProblem]

    var body: some View {
        ForEach(problems, id: \.self) { PlanMessage($0.messageKey) }
    }
}

// MARK: Textes

enum PlanText {
    /// « 15 mai », avec l'année quand ce n'est pas celle-ci.
    static func day(_ day: DayKey, today: DayKey) -> String {
        let zone = TimeZone(identifier: "UTC") ?? .current
        var style = Date.FormatStyle.dateTime.day().month(.wide)
        if day.year != today.year { style = style.year() }
        style.timeZone = zone
        return day.settingsDate(in: zone).formatted(style)
    }

    /// Une taille lue comme on la dit : « 1,65 m ».
    static func meters(_ cm: Double) -> String {
        Measurement(value: cm / 100, unit: UnitLength.meters)
            .formatted(.measurement(width: .abbreviated, usage: .asProvided, numberFormatStyle: .number.precision(.fractionLength(2))))
    }

    static func signed(_ kcal: Double) -> String {
        "\(kcal < 0 ? "−" : "+") \(Format.whole(abs(kcal)))"
    }

    static func paceTitle(_ weeklyKg: Double) -> LocalizedStringKey {
        switch weeklyKg {
        case 0.25: "plan.pace.easy"
        case 0.5: "plan.pace.steady"
        default: "plan.pace.current"
        }
    }

    static func term(_ term: PlanBreakdown.Term) -> Text {
        switch term {
        case .rest: return Text("plan.line.rest")
        case .gestures: return Text("plan.line.gestures")
        case .job: return Text("plan.line.job")
        case .steps(let steps): return Text("plan.line.steps \(steps.formatted())")
        case .sessions(let perWeek, let each):
            if perWeek == 1 { return Text("plan.line.oneSession \(Format.whole(each))") }
            return Text("plan.line.sessions \(perWeek.formatted(.number.precision(.fractionLength(0...1)))) \(Format.whole(each))")
        case .activity: return Text("plan.line.activity")
        case .adjustment: return Text("plan.line.adjustment")
        case .digestion: return Text("plan.line.digestion")
        }
    }
}

extension PlanProblem {
    var messageKey: LocalizedStringKey {
        switch self {
        case .bodyIncomplete: "plan.problem.body"
        case .targetWrongSide: "settings.plan.issue.wrongSide"
        case .targetTooLow: "plan.target.tooLow"
        case .loseMinor: "plan.minor.detail"
        case .dateMissing, .datePast: "settings.plan.issue.dateInPast"
        case .dateNeedsTarget: "plan.problem.dateNeedsTarget"
        case .paceMissing: "plan.problem.pace"
        case .paceTooFast: "plan.problem.tooFast"
        case .stepsTooLow: "plan.problem.steps"
        case .caloriesTooLow: "plan.problem.calories"
        case .caloriesTooHigh: "plan.problem.caloriesHigh"
        case .sessionsOutOfBounds: "plan.problem.sessions"
        case .other: "plan.problem.other"
        }
    }
}

extension PlanNotice {
    var messageKey: LocalizedStringKey {
        switch self {
        case .intakeFloor: "plan.notice.floor"
        case .manualContradicts: "plan.notice.contradicts"
        case .manualUnbalanced: "plan.notice.unbalanced"
        case .macrosExceed: "plan.notice.macros"
        case .targetReached: "plan.notice.reached"
        case .targetFar: "plan.notice.far"
        case .targetHigh: "plan.notice.high"
        case .paceAggressive: "plan.notice.aggressive"
        }
    }
}

extension GoalType {
    /// La réponse telle qu'on la choisit : « Perdre du poids ».
    var questionTitleKey: LocalizedStringKey {
        switch self {
        case .lose: "plan.goal.lose"
        case .maintain: "plan.goal.maintain"
        case .gain: "plan.goal.gain"
        }
    }

    var questionDetailKey: LocalizedStringKey {
        switch self {
        case .lose: "plan.goal.lose.detail"
        case .maintain: "plan.goal.maintain.detail"
        case .gain: "plan.goal.gain.detail"
        }
    }
}

extension ActivityLevel {
    /// Le mouvement au travail ou en cours, sans le sport.
    var titleKey: LocalizedStringKey {
        switch self {
        case .sedentary: "activity.sedentary"
        case .light: "activity.light"
        case .moderate: "activity.moderate"
        case .active: "activity.active"
        case .athlete: "activity.athlete"
        }
    }

    var exampleKey: LocalizedStringKey {
        switch self {
        case .sedentary: "activity.sedentary.detail"
        case .light: "activity.light.detail"
        case .moderate: "activity.moderate.detail"
        case .active: "activity.active.detail"
        case .athlete: "activity.athlete.detail"
        }
    }
}
