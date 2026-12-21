import SwiftUI
import FadioFeatures

/// L'onglet Semaine : les sept jours, le plan, les programmes, le bilan, le mois.
struct WeekTabView: View {
    @Environment(AppModel.self) private var app
    @State private var holder = WeekModelHolder()

    var body: some View {
        WeekContent(model: holder.model(context: app.context ?? FadioContext.stub()))
    }
}

/// Garde le modèle de la semaine pour la durée de l'onglet.
@MainActor
final class WeekModelHolder {
    private var stored: WeekModel?

    func model(context: FadioContext) -> WeekModel {
        if let stored { return stored }
        let created = WeekModel(context: context)
        stored = created
        return created
    }
}

private struct WeekContent: View {
    let model: WeekModel
    @Environment(AppModel.self) private var app

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: FadioSpacing.m) {
                WeekSections(model: model)
            }
            .padding(.horizontal, FadioSpacing.m)
            .padding(.bottom, FadioSpacing.xxl)
        }
        .background(.fadioBackground)
        .navigationTitle(Text("today.week.title"))
        .task(id: app.syncGeneration) { await model.load() }
        .refreshable { await model.load() }
    }
}

/// Les sections de la semaine, sans défilement : posées dans l'onglet Semaine (Entraînement)
/// et dans la vue « Semaine » d'Aujourd'hui. Le chargement est déclenché par la vue qui les accueille.
struct WeekSections: View {
    let model: WeekModel

    var body: some View {
        // Le navigateur reste là pendant le chargement et en cas d'erreur (semaine passée sans cache hors ligne).
        WeekNavigator(model: model)
        if model.days.value == nil, let error = model.days.error {
            ErrorStateView(message: error.userMessage) { await model.load() }
                .frame(minHeight: 320)
        } else if model.days.value == nil {
            LoadingStateView()
                .frame(minHeight: 320)
        } else {
            if model.days.isStale { StaleNotice() }
            WeekDaysCard(model: model)
            PlanCard(model: model)
            ProgramsCard(model: model)
            InsightCard(model: model)
            MonthCard(model: model)
        }
    }
}

private struct WeekNavigator: View {
    let model: WeekModel

    var body: some View {
        HStack {
            Button {
                Haptics.selection()
                Task { await model.previousWeek() }
            } label: {
                Image(systemName: "chevron.left")
            }
            .buttonStyle(.fadioIcon)
            .accessibilityLabel(Text("today.week.nav.previous"))
            Spacer()
            Text(verbatim: rangeText)
                .font(.headline.weight(.heavy))
                .foregroundStyle(.fadioInk)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            Spacer()
            Button {
                Haptics.selection()
                Task { await model.nextWeek() }
            } label: {
                Image(systemName: "chevron.right")
            }
            .buttonStyle(.fadioIcon)
            .disabled(model.isCurrentWeek)
            .opacity(model.isCurrentWeek ? 0.4 : 1)
            .accessibilityLabel(Text("today.week.nav.next"))
        }
    }

    private var rangeText: String {
        let context = model.context
        let start = TodayText.format(model.weekStart, context: context, .dateTime.day().month(.abbreviated))
        let end = TodayText.format(model.weekEnd, context: context, .dateTime.day().month(.abbreviated))
        return "\(start) – \(end)"
    }
}

private struct WeekDaysCard: View {
    let model: WeekModel
    @Environment(AppRouter.self) private var router
    @Environment(TodayModel.self) private var today

    var body: some View {
        TodayCard {
            HStack {
                Text("today.week.days.title")
                    .font(.title3.weight(.bold))
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                if let days = model.days.value {
                    let counts = WeekBuilder.workoutCounts(days)
                    Text(verbatim: String(localized: "today.week.workouts.count \(counts.done)"))
                        .font(.subheadline)
                        .foregroundStyle(.fadioInk2)
                }
            }
            ForEach(model.days.value ?? []) { day in
                Button {
                    open(day)
                } label: {
                    WeekDayRow(day: day, context: model.context)
                }
                .buttonStyle(.plain)
                .disabled(day.isFuture && day.planned.isEmpty)
            }
        }
    }

    private func open(_ day: WeekDay) {
        if day.isFuture, let planned = day.planned.first {
            router.present(.workout(.session(id: planned.id)))
            return
        }
        router.show(.today)
        Task { await today.show(day.day) }
    }
}

private struct WeekDayRow: View {
    let day: WeekDay
    let context: FadioContext

    var body: some View {
        HStack(spacing: 12) {
            Text(verbatim: TodayText.shortDay(day.day, context: context))
                .font(.subheadline.weight(day.isToday ? .bold : .regular))
                .foregroundStyle(day.isToday ? Color.fadioVioletText : Color.fadioInk)
                .frame(minWidth: 64, alignment: .leading)
            VStack(alignment: .leading, spacing: 2) {
                if let kcal = day.kcalIn {
                    Text(verbatim: TodayText.kcal(kcal))
                        .font(.subheadline.monospacedDigit())
                }
                if let measures = measuresText {
                    Text(verbatim: measures)
                        .font(.footnote)
                        .foregroundStyle(.fadioInk2)
                }
                if !day.hasData && day.planned.isEmpty {
                    Text(day.isFuture ? LocalizedStringKey("today.week.day.future") : LocalizedStringKey("today.week.day.empty"))
                        .font(.footnote)
                        .foregroundStyle(.fadioInk2)
                }
            }
            Spacer()
            ForEach(day.completed, id: \.id) { _ in
                Image(systemName: "checkmark.circle.fill")
                    .foregroundStyle(Color.fadioSuccessText)
                    .accessibilityHidden(true)
            }
            ForEach(day.planned + day.inProgress, id: \.id) { _ in
                Image(systemName: "circle.dashed")
                    .foregroundStyle(Color.fadioCoralText)
                    .accessibilityHidden(true)
            }
        }
        .frame(minHeight: 44)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityValue(Text(verbatim: workoutsSummary))
    }

    /// Poids et pas du jour, seulement s'ils ont été mesurés (le modèle a déjà écarté les 0 de la base).
    private var measuresText: String? {
        let parts = [day.weight.map(Format.kg), day.steps.map(TodayText.steps)].compactMap { $0 }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    private var workoutsSummary: String {
        var parts: [String] = []
        if !day.completed.isEmpty { parts.append(String(localized: "today.week.day.done \(day.completed.count)")) }
        let planned = day.planned.count + day.inProgress.count
        if planned > 0 { parts.append(String(localized: "today.week.day.planned \(planned)")) }
        return parts.joined(separator: ", ")
    }
}

private struct PlanCard: View {
    let model: WeekModel
    @Environment(AppRouter.self) private var router

    var body: some View {
        TodayCard {
            Text("today.week.plan.title")
                .font(.title3.weight(.bold))
                .accessibilityAddTraits(.isHeader)
            if let settings = model.settings {
                if let goal = settings.kcalInGoal {
                    LabeledContent("today.week.plan.kcal") { Text(verbatim: TodayText.kcal(goal)).monospacedDigit().foregroundStyle(.fadioInk) }
                }
                if let steps = settings.stepGoal {
                    LabeledContent("today.week.plan.steps") { Text(verbatim: TodayText.steps(steps)).monospacedDigit().foregroundStyle(.fadioInk) }
                }
                if let water = settings.hydrationGoal {
                    LabeledContent("today.week.plan.water") { Text(verbatim: Format.liters(water)).monospacedDigit().foregroundStyle(.fadioInk) }
                }
                if settings.goalPlan?.isAdaptive == true {
                    Label("today.week.plan.adaptive", systemImage: "bolt.fill")
                        .font(.footnote)
                        .foregroundStyle(Color.fadioSuccessText)
                }
            } else {
                Text("today.week.plan.unknown")
                    .font(.subheadline)
                    .foregroundStyle(.fadioInk2)
            }
            Button("today.week.plan.edit") {
                router.present(.settings(.goalPlan))
            }
            .buttonStyle(.fadioSecondary)
        }
    }
}

private struct ProgramsCard: View {
    let model: WeekModel
    @Environment(AppRouter.self) private var router

    var body: some View {
        TodayCard {
            Text("today.week.programs.title")
                .font(.title3.weight(.bold))
                .accessibilityAddTraits(.isHeader)
            if model.routines.isEmpty {
                Text("today.week.programs.empty")
                    .font(.subheadline)
                    .foregroundStyle(.fadioInk2)
            } else {
                ForEach(model.routines.prefix(4)) { routine in
                    Button {
                        router.present(.workout(.routine(id: routine.id)))
                    } label: {
                        HStack {
                            Image(systemName: "list.bullet.rectangle")
                                .foregroundStyle(.fadioViolet)
                                .accessibilityHidden(true)
                            Text(verbatim: routine.name ?? String(localized: "today.week.programs.unnamed"))
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.caption.weight(.bold))
                                .foregroundStyle(.fadioInk3)
                                .accessibilityHidden(true)
                        }
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            ViewThatFits(in: .horizontal) {
                HStack { programButtons }
                VStack(alignment: .leading) { programButtons }
            }
        }
    }

    @ViewBuilder
    private var programButtons: some View {
        Button("today.week.programs.all") { router.present(.workout(.programs)) }
            .buttonStyle(.fadioSecondary)
        Button("today.week.programs.schedule") { router.present(.workout(.schedule(routineId: nil))) }
            .buttonStyle(.fadioSecondary)
        Button("today.week.programs.history") { router.present(.workout(.history)) }
            .buttonStyle(.fadioSecondary)
    }
}

private struct InsightCard: View {
    let model: WeekModel
    @Environment(AppRouter.self) private var router

    var body: some View {
        TodayCard {
            Text("today.week.insight.title")
                .font(.title3.weight(.bold))
                .accessibilityAddTraits(.isHeader)
            switch model.insight {
            case .idle, .loading:
                ProgressView().frame(maxWidth: .infinity)
            case .available(let insight):
                InsightBody(insight: insight)
                Button("today.week.insight.open") {
                    router.present(.today(.insight(periodStart: model.insightWeekStart)))
                }
                .buttonStyle(.fadioSecondary)
            case .none(let canGenerate):
                Text(canGenerate ? LocalizedStringKey("today.week.insight.none") : LocalizedStringKey("today.week.insight.offline"))
                    .font(.subheadline)
                    .foregroundStyle(.fadioInk2)
                if canGenerate {
                    Button("today.week.insight.generate") { Task { await model.generateInsight() } }
                        .buttonStyle(.fadioPrimary)
                }
            case .generating:
                HStack(spacing: 8) {
                    ProgressView()
                    Text("today.week.insight.generating")
                }
                .accessibilityElement(children: .combine)
            case .needsOpenAIKey:
                Text("today.insight.needsKey")
                    .font(.subheadline)
                    .foregroundStyle(.fadioInk2)
                Button("today.insight.addKey") { router.present(.settings(.openAIKey)) }
                    .buttonStyle(.fadioPrimary)
            case .failed(let error):
                Text(verbatim: error.userMessage)
                    .font(.subheadline)
                    .foregroundStyle(.fadioInk2)
                Button("action.retry") { Task { await model.load() } }
                    .buttonStyle(.fadioSecondary)
            }
        }
    }
}

/// Le texte d'un bilan : rédigé s'il y a une clé OpenAI, sinon les points clés.
struct InsightBody: View {
    let insight: Insight

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let title = insight.title {
                Text(verbatim: title).font(.headline)
            }
            if insight.hasNarrative, let text = insight.text {
                Text(verbatim: text)
                    .font(.body)
                    .fixedSize(horizontal: false, vertical: true)
            }
            ForEach(Array(insight.highlights.enumerated()), id: \.offset) { _, line in
                Label {
                    Text(verbatim: line).fixedSize(horizontal: false, vertical: true)
                } icon: {
                    Image(systemName: "sparkle").foregroundStyle(.fadioViolet)
                }
                .font(.subheadline)
            }
            if !insight.hasNarrative && insight.highlights.isEmpty {
                Text("today.insight.numbersOnly")
                    .font(.subheadline)
                    .foregroundStyle(.fadioInk2)
            }
        }
    }
}

private struct MonthCard: View {
    let model: WeekModel
    @State private var focusDraft = ""
    @State private var newGoal = ""
    @State private var isEditingFocus = false

    var body: some View {
        TodayCard {
            Text(verbatim: monthTitle)
                .font(.title3.weight(.bold))
                .accessibilityAddTraits(.isHeader)

            if isEditingFocus {
                TextField("today.week.month.focus.placeholder", text: $focusDraft, axis: .vertical)
                    .padding(.horizontal, FadioSpacing.s)
                    .padding(.vertical, FadioSpacing.xs)
                    .frame(minHeight: 44)
                    .background(.fadioSurface2, in: RoundedRectangle(cornerRadius: FadioRadius.control, style: .continuous))
                HStack {
                    Button("action.cancel") { isEditingFocus = false }
                        .buttonStyle(.fadioSecondary)
                    Button("today.week.month.focus.save") {
                        Task {
                            await model.saveMonthFocus(focusDraft)
                            isEditingFocus = false
                        }
                    }
                    .buttonStyle(.fadioPrimary)
                }
            } else {
                Button {
                    focusDraft = model.monthFocus ?? ""
                    isEditingFocus = true
                } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("today.week.month.focus")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(.fadioInk2)
                        if let focus = model.monthFocus, !focus.isEmpty {
                            Text(verbatim: focus).font(.body)
                        } else {
                            Text("today.week.month.focus.empty").font(.body).foregroundStyle(.fadioInk2)
                        }
                    }
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityHint(Text("today.week.month.focus.hint"))
            }

            Text("today.week.month.goals")
                .font(.caption.weight(.bold))
                .foregroundStyle(.fadioInk2)
            ForEach(Array(model.monthGoals.enumerated()), id: \.offset) { index, goal in
                HStack {
                    Button {
                        Task { await model.toggleGoal(at: index) }
                    } label: {
                        Label {
                            Text(verbatim: goal.label ?? "—")
                                .strikethrough(goal.done == true)
                        } icon: {
                            Image(systemName: checkSymbol(goal.done == true))
                                .foregroundStyle(goal.done == true ? Color.fadioSuccessText : Color.fadioInk3)
                        }
                        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(goal.done == true ? .isSelected : [])
                    Button(role: .destructive) {
                        Task { await model.removeGoal(at: index) }
                    } label: {
                        Image(systemName: "trash")
                            .foregroundStyle(.fadioCoralText)
                            .frame(minWidth: 44, minHeight: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(Text("today.week.month.goal.remove"))
                }
            }
            HStack {
                TextField("today.week.month.goal.placeholder", text: $newGoal)
                    .onSubmit(addGoal)
                    .padding(.horizontal, FadioSpacing.s)
                    .frame(minHeight: 44)
                    .background(.fadioSurface2, in: RoundedRectangle(cornerRadius: FadioRadius.control, style: .continuous))
                Button(action: addGoal) {
                    Image(systemName: "plus.circle.fill")
                        .font(.title2)
                        .foregroundStyle(.fadioViolet)
                        .frame(minWidth: 44, minHeight: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(newGoal.trimmingCharacters(in: .whitespaces).isEmpty)
                .accessibilityLabel(Text("today.week.month.goal.add"))
            }
        }
    }

    private func checkSymbol(_ done: Bool) -> String {
        done ? "checkmark.circle.fill" : "circle"
    }

    private var monthTitle: String {
        let first = DayKey("\(model.month.rawValue)-01") ?? model.weekStart
        return TodayText.format(first, context: model.context, .dateTime.month(.wide).year())
    }

    private func addGoal() {
        let text = newGoal
        newGoal = ""
        Task { await model.addGoal(text) }
    }
}
