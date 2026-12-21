import SwiftUI
import Charts
import FadioFeatures

// Feuilles de détail de la refonte d'Aujourd'hui : balance énergétique, projection du poids,
// résumé du soir, sommeil et performances. La logique vit dans FadioFeatures/Today (testée).

/// L'historique partagé (celui de la session), sinon un modèle neuf sur le même contexte.
private struct HistoryResolver {
    let shared: TodayHistoryModel?
    let context: FadioContext

    @MainActor
    func resolve() -> TodayHistoryModel {
        shared ?? TodayHistoryModel(context: context)
    }
}

/// Le cadre commun : titre, fond lavande, bouton « OK ».
private struct DetailScaffold<Content: View>: View {
    let title: LocalizedStringKey
    @ViewBuilder let content: Content
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: FadioSpacing.s) { content }
                    .padding(.horizontal, FadioSpacing.m)
                    .padding(.bottom, FadioSpacing.xxl)
            }
            .background(.fadioBackground)
            .navigationTitle(Text(title))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("action.done") { dismiss() }
                }
            }
        }
        .presentationDragIndicator(.visible)
    }
}

/// Une ligne de liste : pastille, titre, détail.
private struct DetailRow: View {
    let symbol: String
    let color: Color
    let title: String
    var detail: String? = nil

    var body: some View {
        HStack(alignment: .top, spacing: FadioSpacing.s) {
            FadioIconBadge(systemName: symbol, color: color, size: 32)
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: title)
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(.fadioInk)
                    .fixedSize(horizontal: false, vertical: true)
                if let detail {
                    Text(verbatim: detail)
                        .font(.footnote)
                        .foregroundStyle(.fadioInk2)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 0)
        }
        .frame(minHeight: 44)
        .accessibilityElement(children: .combine)
    }
}

/// Un chiffre clé : valeur et libellé.
private struct KeyFigure: View {
    let value: String
    let label: String
    var color: Color = .fadioInk

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(verbatim: value)
                .font(.title3.weight(.heavy).monospacedDigit())
                .foregroundStyle(color)
                .minimumScaleFactor(0.7)
                .lineLimit(1)
            Text(verbatim: label)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.fadioInk2)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(FadioSpacing.s)
        .background(.fadioSurface, in: RoundedRectangle(cornerRadius: FadioRadius.control, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Balance énergétique

struct EnergyDetailSheet: View {
    let day: DayKey
    @Environment(TodayModel.self) private var sharedToday: TodayModel?
    @Environment(TodayHistoryModel.self) private var sharedHistory: TodayHistoryModel?
    @Environment(\.fadioContext) private var context
    @State private var summary: Loadable<DaySummary> = .idle
    @State private var history: TodayHistoryModel?

    var body: some View {
        DetailScaffold(title: "today.widget.energy") {
            if let value = summary.value {
                EnergyDetailContent(balance: EnergyBalance(summary: value), days: days(value))
            } else if let error = summary.error {
                ErrorStateView(message: error.userMessage) { await load() }
                    .frame(minHeight: 320)
            } else {
                LoadingStateView().frame(minHeight: 320)
            }
        }
        .task { await load() }
    }

    private func days(_ value: DaySummary) -> [BalanceDay] {
        guard let history else { return [] }
        let balance = EnergyBalance(summary: value).balance
        if day == history.endDay { return history.balanceDays(todayBalance: balance) }
        return EnergyHistory.lastDays(entries: history.entries.value ?? [], endingAt: day, count: 7, todayBalance: balance)
    }

    private func load() async {
        if let shared = sharedToday, shared.day == day, let value = shared.summary.value {
            summary = .loaded(value, isStale: shared.summary.isStale)
        } else {
            summary = await context.reader.load(Endpoints.day(day), previous: summary, as: DaySummary.self)
        }
        let model = HistoryResolver(shared: sharedHistory, context: context).resolve()
        if model.entries.value == nil { await model.load() }
        history = model
    }
}

private struct EnergyDetailContent: View {
    let balance: EnergyBalance
    let days: [BalanceDay]

    var body: some View {
        FadioCard(style: .tinted(.fadioViolet)) {
            Text(verbatim: headline)
                .font(.title3.weight(.heavy))
                .foregroundStyle(.fadioInk)
                .fixedSize(horizontal: false, vertical: true)
            if let goal = balance.balanceGoal {
                Text(verbatim: String(localized: "today.energy.planGoal \(TodayText.signed(goal))"))
                    .font(.subheadline)
                    .foregroundStyle(.fadioInk2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if balance.balanceOnTarget {
                Label("today.energy.onTarget", systemImage: "checkmark.circle.fill")
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(.fadioSuccessText)
            }
        }
        .accessibilityElement(children: .combine)

        FadioCard {
            Text("today.energy.outTitle")
                .font(.headline)
                .accessibilityAddTraits(.isHeader)
            let scale = max(balance.totalOut ?? 0, balance.eaten ?? 0, 1)
            CascadeRow(title: String(localized: "today.energy.baseTitle"), detail: String(localized: "today.energy.baseDetail"),
                       value: balance.base, offset: 0, scale: scale, color: Color.fadioViolet.opacity(0.55), text: balance.base.map(Format.whole))
            CascadeRow(title: String(localized: "today.energy.activeTitle"),
                       detail: balance.steps.map { TodayText.steps($0) },
                       value: balance.active, offset: balance.base ?? 0, scale: scale, color: .fadioCoral,
                       text: balance.active.map { "+" + Format.whole($0) })
            CascadeRow(title: String(localized: "today.energy.tefTitle"), detail: String(localized: "today.energy.tefDetail"),
                       value: balance.tef, offset: (balance.base ?? 0) + (balance.active ?? 0), scale: scale, color: .fadioAmber,
                       text: balance.tef.map { "+" + Format.whole($0) })
            CascadeRow(title: String(localized: "today.energy.totalTitle"), detail: nil,
                       value: balance.totalOut, offset: 0, scale: scale, color: .fadioInk, text: balance.totalOut.map(Format.whole))
            Divider()
            Text("today.energy.inTitle")
                .font(.headline)
                .accessibilityAddTraits(.isHeader)
            CascadeRow(title: String(localized: "today.energy.eaten"), detail: balance.goal.map { String(localized: "today.ring.goal \(Format.whole($0))") },
                       value: balance.eaten, offset: 0, scale: scale, color: .fadioViolet, text: balance.eaten.map(Format.whole))
            if let value = balance.balance, let eaten = balance.eaten {
                CascadeRow(title: String(localized: "today.energy.balance"), detail: nil,
                           value: abs(value), offset: value < 0 ? eaten : (balance.totalOut ?? 0), scale: scale,
                           color: balance.balanceOnTarget ? .fadioSuccess : .fadioViolet, text: TodayText.signed(value))
            }
        }

        if !days.isEmpty {
            FadioSectionHeader("today.energy.week")
            FadioCard {
                BalanceWeekChart(days: days, goal: balance.balanceGoal)
                if let average = EnergyHistory.average(days) {
                    Text(verbatim: String(localized: "today.energy.average \(TodayText.signed(average))"))
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(.fadioInk2)
                }
            }
        }
        Text("today.energy.footer")
            .font(.footnote)
            .foregroundStyle(.fadioInk3)
            .fixedSize(horizontal: false, vertical: true)
    }

    private var headline: String {
        guard let value = balance.balance else { return String(localized: "today.ring.empty") }
        return String(localized: "today.energy.sofar \(TodayText.signed(value))")
    }
}

/// Une marche de la cascade : un segment posé à son décalage, la valeur écrite à droite.
private struct CascadeRow: View {
    let title: String
    let detail: String?
    let value: Double?
    let offset: Double
    let scale: Double
    let color: Color
    let text: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 0) {
                    Text(verbatim: title)
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(.fadioInk)
                    if let detail {
                        Text(verbatim: detail)
                            .font(.caption)
                            .foregroundStyle(.fadioInk2)
                    }
                }
                Spacer(minLength: FadioSpacing.xs)
                Text(verbatim: text ?? "—")
                    .font(.subheadline.weight(.heavy).monospacedDigit())
                    .foregroundStyle(.fadioInk)
            }
            GeometryReader { geometry in
                let width = geometry.size.width
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.fadioTrack)
                    Capsule()
                        .fill(color)
                        .frame(width: max(6, width * CGFloat(min(max((value ?? 0) / scale, 0), 1))))
                        .offset(x: width * CGFloat(min(max(offset / scale, 0), 1)))
                        .opacity(value == nil ? 0 : 1)
                }
            }
            .frame(height: 8)
            .clipShape(Capsule())
            .accessibilityHidden(true)
        }
        .accessibilityElement(children: .combine)
    }
}

/// La balance des 7 derniers jours, contre l'objectif (ligne pointillée). Le jour en cours est mis en avant.
private struct BalanceWeekChart: View {
    let days: [BalanceDay]
    let goal: Double?
    @Environment(\.fadioContext) private var context

    var body: some View {
        Chart {
            ForEach(days) { item in
                if let value = item.balance {
                    BarMark(x: .value(LocalizedStringKey("today.chart.day"), TodayText.format(item.day, context: context, .dateTime.weekday(.narrow).day())),
                            y: .value(LocalizedStringKey("today.chart.balance"), value))
                        .foregroundStyle(item.isToday ? Color.fadioViolet : Color.fadioViolet.opacity(0.45))
                        .cornerRadius(4)
                }
            }
            if let goal {
                RuleMark(y: .value(LocalizedStringKey("today.chart.goal"), goal))
                    .lineStyle(StrokeStyle(lineWidth: 1.5, dash: [4, 4]))
                    .foregroundStyle(Color.fadioSuccess)
            }
        }
        .chartYAxis {
            AxisMarks(values: .automatic(desiredCount: 4))
        }
        .frame(height: 160)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("today.energy.week"))
        .accessibilityValue(Text(verbatim: summary))
    }

    private var summary: String {
        days.compactMap { item in
            item.balance.map { "\(TodayText.format(item.day, context: context, .dateTime.weekday(.wide))) \(TodayText.signed($0))" }
        }
        .joined(separator: ", ")
    }
}

// MARK: - Projection du poids

struct WeightProjectionSheet: View {
    @Environment(TodayHistoryModel.self) private var sharedHistory: TodayHistoryModel?
    @Environment(TodayModel.self) private var sharedToday: TodayModel?
    @Environment(AppModel.self) private var app
    @Environment(AppRouter.self) private var router
    @Environment(\.fadioContext) private var context
    @State private var history: TodayHistoryModel?

    var body: some View {
        DetailScaffold(title: "today.weight.projection.title") {
            if let history {
                content(history)
            } else {
                LoadingStateView().frame(minHeight: 320)
            }
        }
        .task {
            let model = HistoryResolver(shared: sharedHistory, context: context).resolve()
            if model.entries.value == nil { await model.load() }
            history = model
        }
    }

    @ViewBuilder
    private func content(_ history: TodayHistoryModel) -> some View {
        let todayWeight = (sharedToday?.isToday ?? false) ? sharedToday?.weightKg : nil
        let trend = history.weightTrend(todayWeight: todayWeight)
        let target = app.profile?.targetWeightKg
        if let trend {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: FadioSpacing.xs) { figures(trend) }
                VStack(spacing: FadioSpacing.xs) { figures(trend) }
            }
            FadioCard {
                WeightProjectionChart(points: history.weights, trend: trend, target: target,
                                      projection: WeightProjection.project(trend, target: target))
            }
            Text(verbatim: projectionText(WeightProjection.project(trend, target: target), target: target))
                .font(.subheadline)
                .foregroundStyle(.fadioInk)
                .fixedSize(horizontal: false, vertical: true)
            Text("today.weight.projection.explain")
                .font(.footnote)
                .foregroundStyle(.fadioInk2)
                .fixedSize(horizontal: false, vertical: true)
        } else {
            FadioCard(style: .tinted(.fadioViolet)) {
                Text("today.weight.projection.notEnough")
                    .font(.headline)
                    .fixedSize(horizontal: false, vertical: true)
                Text("today.weight.projection.notEnough.detail")
                    .font(.subheadline)
                    .foregroundStyle(.fadioInk2)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        Button {
            router.present(.today(.weight(day: context.today)))
        } label: {
            Label("today.now.action.weigh", systemImage: "scalemass.fill")
        }
        .buttonStyle(.fadioPrimary)
        ViewThatFits(in: .horizontal) {
            HStack(spacing: FadioSpacing.xs) { links }
            VStack(alignment: .leading, spacing: FadioSpacing.xs) { links }
        }
    }

    @ViewBuilder
    private var links: some View {
        Button("today.weight.history") { router.present(.you(.weightHistory)) }
            .buttonStyle(.fadioSecondary)
        Button("today.weight.goal") { router.present(.settings(.goalPlan)) }
            .buttonStyle(.fadioSecondary)
    }

    @ViewBuilder
    private func figures(_ trend: WeightTrend) -> some View {
        KeyFigure(value: Format.kg(trend.latest.kg), label: latestLabel(trend.latest))
        KeyFigure(value: Format.kg(trend.smoothed), label: String(localized: "today.weight.smoothed"))
        KeyFigure(value: TodayText.signedKg(trend.slopePerWeek), label: String(localized: "today.weight.perWeek"),
                  color: trend.slopePerWeek <= 0 ? .fadioSuccessText : .fadioInk)
    }

    /// « Dernière pesée », avec son âge si elle n'est pas du jour (« Dernière pesée il y a 3 j »).
    private func latestLabel(_ latest: WeightPoint) -> String {
        let age = MeasuredValues.ageDays(of: latest.day, today: context.today)
        guard let ageText = TodayText.age(days: age) else { return String(localized: "today.weight.latest") }
        return String(localized: "you.weight.latest.age \(ageText)")
    }

    private func projectionText(_ projection: WeightProjection, target: Double?) -> String {
        switch projection {
        case .noTarget:
            return String(localized: "today.weight.projection.noTarget")
        case .reached:
            return String(localized: "today.weight.projection.reached")
        case .eta(let day, _):
            let date = TodayText.format(day, context: context, .dateTime.day().month(.wide).year())
            return String(localized: "today.weight.projection.eta \(Format.kg(target ?? 0)) \(date)")
        case .wrongDirection:
            return String(localized: "today.weight.projection.wrongDirection \(Format.kg(target ?? 0))")
        case .tooSlow:
            return String(localized: "today.weight.projection.tooSlow")
        }
    }
}

/// Les pesées (points), la tendance (trait) et la projection (pointillé) jusqu'au poids visé.
private struct WeightProjectionChart: View {
    let points: [WeightPoint]
    let trend: WeightTrend
    let target: Double?
    let projection: WeightProjection
    @Environment(\.fadioContext) private var context

    private var trendStart: DayKey { trend.endDay.adding(days: -6) }

    private var projectionEnd: DayKey? {
        if case .eta(let day, _) = projection { return day }
        return nil
    }

    var body: some View {
        Chart {
            ForEach(points) { point in
                PointMark(x: .value(LocalizedStringKey("today.chart.date"), context.startOfDay(point.day), unit: .day, calendar: context.calendar),
                          y: .value(LocalizedStringKey("today.chart.weight"), point.kg))
                    .foregroundStyle(Color.fadioInk3)
                    .symbolSize(24)
            }
            LineMark(x: .value(LocalizedStringKey("today.chart.date"), context.startOfDay(trendStart), unit: .day, calendar: context.calendar),
                     y: .value(LocalizedStringKey("today.chart.weight"), trend.value(on: trendStart)),
                     series: .value(LocalizedStringKey("today.chart.series"), "trend"))
                .foregroundStyle(Color.fadioViolet)
                .lineStyle(StrokeStyle(lineWidth: 3, lineCap: .round))
            LineMark(x: .value(LocalizedStringKey("today.chart.date"), context.startOfDay(trend.endDay), unit: .day, calendar: context.calendar),
                     y: .value(LocalizedStringKey("today.chart.weight"), trend.smoothed),
                     series: .value(LocalizedStringKey("today.chart.series"), "trend"))
                .foregroundStyle(Color.fadioViolet)
                .lineStyle(StrokeStyle(lineWidth: 3, lineCap: .round))
            if let end = projectionEnd {
                LineMark(x: .value(LocalizedStringKey("today.chart.date"), context.startOfDay(trend.endDay), unit: .day, calendar: context.calendar),
                         y: .value(LocalizedStringKey("today.chart.weight"), trend.smoothed),
                         series: .value(LocalizedStringKey("today.chart.series"), "projection"))
                    .foregroundStyle(Color.fadioViolet)
                    .lineStyle(StrokeStyle(lineWidth: 2, dash: [6, 5]))
                LineMark(x: .value(LocalizedStringKey("today.chart.date"), context.startOfDay(end), unit: .day, calendar: context.calendar),
                         y: .value(LocalizedStringKey("today.chart.weight"), trend.value(on: end)),
                         series: .value(LocalizedStringKey("today.chart.series"), "projection"))
                    .foregroundStyle(Color.fadioViolet)
                    .lineStyle(StrokeStyle(lineWidth: 2, dash: [6, 5]))
            }
            if let target {
                RuleMark(y: .value(LocalizedStringKey("today.chart.goal"), target))
                    .lineStyle(StrokeStyle(lineWidth: 1.5, dash: [4, 4]))
                    .foregroundStyle(Color.fadioSuccess)
            }
        }
        .chartYScale(domain: .automatic(includesZero: false))
        .frame(height: 200)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("today.weight.projection.chart"))
        .accessibilityValue(Text(verbatim: String(localized: "today.weight.projection.chart.value \(Format.kg(trend.smoothed)) \(TodayText.signedKg(trend.slopePerWeek))")))
    }
}

// MARK: - Résumé du soir

struct EveningRecapSheet: View {
    let day: DayKey
    @Environment(TodayModel.self) private var today
    @Environment(TodayHistoryModel.self) private var sharedHistory: TodayHistoryModel?
    @Environment(AppRouter.self) private var router
    @Environment(\.fadioContext) private var context

    var body: some View {
        let isShown = today.day == day
        let recap = EveningRecap.build(summary: isShown ? today.summary.value : nil,
                                       sessions: isShown ? (today.sessions.value ?? []) : [],
                                       extraWater: today.pendingWater[day] ?? 0,
                                       tomorrowSessions: day == context.today ? (sharedHistory?.tomorrowSessions ?? []) : [])
        DetailScaffold(title: "today.evening.title") {
            Text(verbatim: TodayText.format(day, context: context, .dateTime.weekday(.wide).day().month(.wide)))
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.fadioInk2)
            if recap.isEmpty {
                FadioCard(style: .tinted(.fadioViolet)) {
                    Text("today.evening.empty")
                        .font(.headline)
                        .fixedSize(horizontal: false, vertical: true)
                }
            } else {
                Text(verbatim: String(localized: "today.evening.headline \(recap.goalsMet) \(recap.goalsTotal)"))
                    .font(.title2.weight(.heavy))
                    .foregroundStyle(.fadioInk)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
                if !recap.wins.isEmpty {
                    FadioSectionHeader("today.evening.wins")
                    FadioCard {
                        ForEach(Array(recap.wins.enumerated()), id: \.offset) { pair in
                            DetailRow(symbol: "checkmark", color: .fadioSuccess, title: title(pair.element), detail: detail(pair.element))
                        }
                    }
                }
                if !recap.toCatchUp.isEmpty {
                    FadioSectionHeader("today.evening.catchUp")
                    FadioCard {
                        ForEach(Array(recap.toCatchUp.enumerated()), id: \.offset) { pair in
                            DetailRow(symbol: symbol(pair.element), color: .fadioSky, title: title(pair.element), detail: detail(pair.element))
                        }
                    }
                }
            }
            FadioSectionHeader("today.evening.tomorrow")
            FadioCard {
                if let workout = recap.tomorrowWorkout {
                    DetailRow(symbol: "dumbbell.fill", color: .fadioCoral,
                              title: workout.name ?? String(localized: "today.feed.workout"),
                              detail: String(localized: "today.feed.workout.planned"))
                } else {
                    DetailRow(symbol: "moon.zzz.fill", color: .fadioViolet, title: String(localized: "today.evening.noWorkout"))
                }
                if let goal = recap.tomorrowKcalGoal {
                    DetailRow(symbol: "fork.knife", color: .fadioCoral, title: String(localized: "today.ring.goal \(Format.whole(goal))"))
                }
                DetailRow(symbol: "bed.double.fill", color: .fadioViolet, title: String(localized: "today.evening.sleepTip"))
            }
            Button {
                router.present(.workout(.schedule(routineId: nil)))
            } label: {
                Label("today.evening.plan", systemImage: "calendar")
            }
            .buttonStyle(.fadioSecondaryWide)
        }
    }

    private func title(_ point: EveningPoint) -> String {
        switch point {
        case .calories: return String(localized: "today.evening.calories")
        case .protein: return String(localized: "macro.protein")
        case .water: return String(localized: "home.water.title")
        case .steps: return String(localized: "today.feed.steps")
        case .workout(let name, _): return name ?? String(localized: "today.feed.workout")
        }
    }

    private func detail(_ point: EveningPoint) -> String {
        switch point {
        case .calories(let balance, let onTarget):
            let value = balance.map { TodayText.signed($0) } ?? "—"
            return onTarget ? String(localized: "today.evening.calories.ok \(value)") : String(localized: "today.evening.calories.off \(value)")
        case .protein(let grams, let goal):
            return "\(Format.grams(grams)) / \(Format.grams(goal))"
        case .water(let liters, let goal):
            return "\(Format.liters(liters)) / \(Format.liters(goal))"
        case .steps(let steps, let goal):
            return "\(Format.whole(steps)) / \(Format.whole(goal))"
        case .workout(_, let done):
            return done ? String(localized: "today.feed.workout.completed") : String(localized: "today.evening.workout.missed")
        }
    }

    private func symbol(_ point: EveningPoint) -> String {
        switch point {
        case .calories: return "flame.fill"
        case .protein: return "fork.knife"
        case .water: return "drop.fill"
        case .steps: return "figure.walk"
        case .workout: return "dumbbell.fill"
        }
    }
}

// MARK: - Sommeil et performances

struct SleepPerformanceSheet: View {
    @Environment(TodayHistoryModel.self) private var sharedHistory: TodayHistoryModel?
    @Environment(AppRouter.self) private var router
    @Environment(\.fadioContext) private var context
    @State private var history: TodayHistoryModel?

    var body: some View {
        DetailScaffold(title: "today.sleep.title") {
            if let history {
                content(history.sleepPerformance)
            } else {
                LoadingStateView().frame(minHeight: 320)
            }
        }
        .task {
            let model = HistoryResolver(shared: sharedHistory, context: context).resolve()
            if model.entries.value == nil { await model.load() }
            history = model
        }
    }

    @ViewBuilder
    private func content(_ result: SleepPerformance) -> some View {
        Text("today.sleep.intro \(result.comparedSessions)")
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(.fadioInk2)
            .fixedSize(horizontal: false, vertical: true)
        if let short = result.shortNightDelta, let long = result.longNightDelta {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: FadioSpacing.xs) { comparison(short: short, long: long) }
                VStack(spacing: FadioSpacing.xs) { comparison(short: short, long: long) }
            }
        } else {
            FadioCard(style: .tinted(.fadioViolet)) {
                Text("today.sleep.notEnough")
                    .font(.subheadline)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        FadioCard {
            if let average = result.averageSleep {
                DetailRow(symbol: "moon.fill", color: .fadioViolet, title: String(localized: "today.sleep.average"),
                          detail: String(localized: "today.sleep.average.detail \(TodayText.sleepDuration(average)) \(TodayText.sleepDuration(SleepPerformance.target))"))
            }
            if let debt = result.sleepDebt {
                DetailRow(symbol: "hourglass", color: .fadioViolet, title: String(localized: "today.sleep.debt"),
                          detail: String(localized: "today.sleep.debt.detail \(TodayText.sleepDuration(debt))"))
            }
            if let hrv = result.averageHRV {
                DetailRow(symbol: "waveform.path.ecg", color: .fadioSuccess, title: String(localized: "today.recovery.hrv"),
                          detail: String(localized: "today.recovery.ms \(Format.whole(hrv))"))
            }
            if let hr = result.averageRestingHR {
                DetailRow(symbol: "heart.fill", color: .fadioCoral, title: String(localized: "today.recovery.restingHr"),
                          detail: String(localized: "today.recovery.bpm \(Format.whole(hr))"))
            }
            if result.averageSleep == nil && result.averageHRV == nil && result.averageRestingHR == nil {
                Text("today.sleep.none")
                    .font(.subheadline)
                    .foregroundStyle(.fadioInk2)
            }
        }
        if let long = result.longNightDelta, long > 0 {
            FadioCard(style: .tinted(.fadioViolet)) {
                Text("today.sleep.tip.title")
                    .font(.headline)
                Text("today.sleep.tip \(TodayText.percent(long))")
                    .font(.subheadline)
                    .foregroundStyle(.fadioInk2)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        Button {
            router.present(.today(.recovery(day: context.today)))
        } label: {
            Label("today.now.action.recovery", systemImage: "bed.double.fill")
        }
        .buttonStyle(.fadioPrimary)
        Text("today.sleep.footer")
            .font(.footnote)
            .foregroundStyle(.fadioInk3)
            .fixedSize(horizontal: false, vertical: true)
    }

    @ViewBuilder
    private func comparison(short: Double, long: Double) -> some View {
        KeyFigure(value: TodayText.percent(short), label: String(localized: "today.sleep.short \(TodayText.sleepDuration(SleepPerformance.threshold))"),
                  color: short < 0 ? .fadioCoralText : .fadioSuccessText)
        KeyFigure(value: TodayText.percent(long), label: String(localized: "today.sleep.long \(TodayText.sleepDuration(SleepPerformance.threshold))"),
                  color: long > 0 ? .fadioSuccessText : .fadioCoralText)
    }
}
