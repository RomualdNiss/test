import SwiftUI
import FadioFeatures

// Ce qui s'affiche sous la barre Fadio : les habitudes de l'heure (champ vide), puis, en écrivant,
// ce que Fadio va noter, la réponse à une question, ou les résultats de recherche.

/// Un petit titre et une carte de lignes.
private struct BarSection<Content: View>: View {
    let title: LocalizedStringKey
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: FadioSpacing.xs) {
            Text(title)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.fadioInk2)
                .padding(.leading, FadioSpacing.xxs)
                .accessibilityAddTraits(.isHeader)
            VStack(spacing: 0) { content() }
                .padding(.horizontal, FadioSpacing.s)
                .background(.fadioSurface, in: RoundedRectangle(cornerRadius: FadioRadius.card, style: .continuous))
        }
    }
}

/// Une ligne de carte qui ouvre quelque chose.
private struct BarLinkRow: View {
    let symbol: String
    let color: Color
    let title: AttributedString
    var detail: AttributedString?
    let action: () -> Void

    init(symbol: String, color: Color, title: String, detail: String? = nil, query: String = "", action: @escaping () -> Void) {
        self.symbol = symbol
        self.color = color
        self.title = SearchHighlight.text(title, query: query)
        self.detail = detail.map { AttributedString($0) }
        self.action = action
    }

    var body: some View {
        Button {
            Haptics.tap()
            action()
        } label: {
            FadioRow(symbol: symbol, color: color, title: title, detail: detail) { FadioRowChevron() }
                .padding(.vertical, FadioSpacing.s)
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Champ vide

/// Ce qu'on note d'habitude à cette heure, puis la séance du jour.
struct BarHabits: View {
    @Environment(FadioBarModel.self) private var bar
    @Environment(TodayModel.self) private var today
    @Environment(TodayHistoryModel.self) private var history

    private static let glass = 0.25

    var body: some View {
        let usual = bar.usualMeal
        let suggestions = bar.suggestions
        BarSection(title: title(hasHabit: usual != nil)) {
            if let usual {
                NoteRow(symbol: "fork.knife", color: .fadioCoral, title: usualTitle(usual.slotKey), detail: usualDetail(usual.meal)) {
                    bar.addUsualMeal()
                }
                Divider()
            } else if let slot = suggestedSlot(suggestions) {
                BarLinkRow(symbol: "fork.knife", color: .fadioCoral, title: TodayText.slotName(slot, label: today.label(forSlot: slot)),
                           detail: String(localized: "today.panel.meal.detail")) {
                    perform(.logMeal(slotKey: slot))
                }
                Divider()
            }
            NoteRow(symbol: "drop.fill", color: .fadioSky, title: String(localized: "bar.habit.water"),
                    detail: TodayText.volume(Self.glass)) {
                bar.addWater(liters: Self.glass)
            }
            if suggestions.contains(.weighIn) {
                Divider()
                BarLinkRow(symbol: "scalemass.fill", color: .fadioViolet, title: String(localized: "bar.habit.weight"), detail: lastWeight) {
                    perform(.weighIn)
                }
            }
        }
        if let workout = suggestions.first(where: isWorkout) {
            workoutSection(workout)
        }
    }

    private func perform(_ suggestion: BarSuggestion) {
        Task { await bar.perform(suggestion) }
    }

    private func suggestedSlot(_ suggestions: [BarSuggestion]) -> String? {
        for case .logMeal(let slot) in suggestions { return slot }
        return nil
    }

    private func isWorkout(_ suggestion: BarSuggestion) -> Bool {
        switch suggestion {
        case .startPlanned, .resume: return true
        case .logMeal, .water, .weighIn, .camera: return false
        }
    }

    @ViewBuilder
    private func workoutSection(_ suggestion: BarSuggestion) -> some View {
        switch suggestion {
        case .resume(let id, let name):
            BarSection(title: "bar.habits.live") {
                BarLinkRow(symbol: "play.fill", color: .fadioViolet, title: String(localized: "bar.suggest.resume"), detail: name ?? exercises(id)) {
                    perform(suggestion)
                }
            }
        case .startPlanned(let id, let name):
            BarSection(title: "bar.habits.planned") {
                BarLinkRow(symbol: "dumbbell.fill", color: .fadioViolet, title: plannedTitle(name), detail: exercises(id)) {
                    perform(suggestion)
                }
            }
        case .logMeal, .water, .weighIn, .camera:
            EmptyView()
        }
    }

    private func plannedTitle(_ name: String?) -> String {
        if let name { return String(localized: "bar.suggest.startNamed \(name)") }
        return String(localized: "bar.suggest.start")
    }

    private func exercises(_ sessionID: String) -> String? {
        guard let session = (today.sessions.value ?? []).first(where: { $0.id == sessionID }),
              let count = session.exerciseCount ?? session.exercises?.count, count > 0 else { return nil }
        return String(localized: "bar.habit.exercises \(count)")
    }

    private func title(hasHabit: Bool) -> LocalizedStringKey {
        guard hasHabit else { return "bar.habits.now" }
        switch today.context.hour {
        case 4..<11: return "bar.habits.morning"
        case 11..<15: return "bar.habits.noon"
        case 15..<18: return "bar.habits.afternoon"
        default: return "bar.habits.evening"
        }
    }

    private func usualTitle(_ slotKey: String) -> String {
        switch slotKey {
        case "breakfast": return String(localized: "bar.usual.breakfast")
        case "lunch": return String(localized: "bar.usual.lunch")
        case "dinner": return String(localized: "bar.usual.dinner")
        default: return String(localized: "bar.usual.snack")
        }
    }

    private func usualDetail(_ meal: MealIdea) -> String {
        let names = meal.itemNames.joined(separator: ", ")
        return meal.kcal > 0 ? names + " · " + TodayText.kcal(meal.kcal) : names
    }

    private var lastWeight: String? {
        guard let last = history.weights.max(by: { $0.day < $1.day }) else { return nil }
        let day = TodayText.pastDay(last.day, context: today.context)
        return String(localized: "bar.habit.lastWeight \(day.localizedCapitalized) \(Format.kg(last.kg))")
    }
}

/// Une habitude qui se note d'un geste, sans quitter le panneau.
private struct NoteRow: View {
    let symbol: String
    let color: Color
    let title: String
    let detail: String
    let action: () -> Void

    var body: some View {
        FadioRow(symbol: symbol, color: color, title: AttributedString(title), detail: AttributedString(detail)) {
            Button("bar.note") {
                Haptics.tap()
                action()
            }
            .buttonStyle(.fadioSecondary)
            .accessibilityLabel(Text("bar.note.a11y \(title)"))
        }
        .padding(.vertical, FadioSpacing.s)
    }
}

// MARK: - En écrivant

struct BarResults: View {
    @Environment(FadioBarModel.self) private var bar
    @Environment(TodayModel.self) private var today
    @Environment(AppRouter.self) private var router
    let reading: BarReading

    var body: some View {
        switch reading {
        case .empty:
            EmptyView()
        case .question(let question):
            BarAnswerView(question: question)
        case .plan(let plan):
            BarPlanView(plan: plan)
        case .single(.food(let query), let day):
            BarSearchResults(query: query, day: day)
        case .single(.choose(_, let options), let day):
            BarSection(title: "bar.choose") {
                ForEach(Array(options.enumerated()), id: \.offset) { index, option in
                    if index > 0 { Divider() }
                    intentRow(option, day: day)
                }
            }
        case .single(let intent, let day):
            BarSection(title: "bar.go") { intentRow(intent, day: day) }
            BarSearchResults(query: bar.text, day: day)
        }
    }

    private func intentRow(_ intent: BarIntent, day: DayKey) -> some View {
        BarLinkRow(symbol: TodayText.intentSymbol(intent), color: TodayText.intentColor(intent),
                   title: TodayText.intent(intent).capitalizedFirst, detail: dayDetail(day)) {
            Task { await bar.handle(intent, on: day) }
        }
    }

    private func dayDetail(_ day: DayKey) -> String? {
        day == today.context.today ? nil : TodayText.dayTitle(day, context: today.context)
    }
}

private extension String {
    /// « ajouter 500 ml » devient « Ajouter 500 ml », le reste intact.
    var capitalizedFirst: String { prefix(1).uppercased() + dropFirst() }
}

/// « Fadio va noter » : une ligne par chose, corrigeable ou retirable, puis un seul bouton.
private struct BarPlanView: View {
    @Environment(FadioBarModel.self) private var bar
    @Environment(TodayModel.self) private var today
    let plan: BarPlan
    @State private var edited: BarLine?

    private var buttonTitle: LocalizedStringKey {
        if plan.lines.isEmpty { return "bar.plan.search" }
        return plan.lines.count == 1 ? LocalizedStringKey("bar.note") : LocalizedStringKey("bar.plan.confirm \(plan.lines.count)")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: FadioSpacing.m) {
            if !plan.lines.isEmpty {
                BarSection(title: "bar.plan.title") {
                    ForEach(plan.lines) { line in
                        if line.id != plan.lines.first?.id { Divider() }
                        row(line)
                    }
                }
            }
            if let food = plan.food {
                BarSection(title: "bar.plan.then") {
                    FadioRow(symbol: "fork.knife", color: .fadioCoral, title: AttributedString(String(localized: "bar.search.food \(food)")),
                             detail: foodDay) { EmptyView() }
                        .padding(.vertical, FadioSpacing.s)
                }
            }
            Button(buttonTitle) {
                Haptics.tap()
                Task { await bar.submit() }
            }
            .buttonStyle(.fadioPrimary)
            if !plan.lines.isEmpty {
                Text("bar.plan.hint")
                    .font(.footnote)
                    .foregroundStyle(.fadioInk2)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .sheet(item: $edited) { line in
            BarLineEditor(line: line) { bar.correct($0) }
        }
    }

    private var foodDay: AttributedString? {
        plan.foodDay == today.context.today ? nil : AttributedString(TodayText.dayTitle(plan.foodDay, context: today.context))
    }

    private func row(_ line: BarLine) -> some View {
        HStack(spacing: 0) {
            Button {
                Haptics.selection()
                edited = line
            } label: {
                FadioRow(symbol: TodayText.intentSymbol(line.intent), color: TodayText.intentColor(line.intent),
                         title: AttributedString(TodayText.line(line.intent)),
                         detail: TodayText.lineDay(line, context: today.context)) { EmptyView() }
                    .padding(.vertical, FadioSpacing.s)
            }
            .buttonStyle(.plain)
            .disabled(BarLineEditor.value(of: line.intent) == nil)
            .accessibilityHint(Text("bar.plan.edit.hint"))
            Button {
                Haptics.selection()
                bar.remove(line)
            } label: {
                Image(systemName: "xmark.circle.fill")
                    .font(.title3)
                    .foregroundStyle(.fadioInk3)
                    .frame(minWidth: 44, minHeight: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text("bar.plan.remove \(TodayText.line(line.intent))"))
        }
    }
}

/// Corrige une ligne avant l'envoi : la valeur et le jour.
private struct BarLineEditor: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.fadioContext) private var context
    let line: BarLine
    let save: (BarLine) -> Void
    @State private var text: String
    @State private var day: DayKey

    init(line: BarLine, save: @escaping (BarLine) -> Void) {
        self.line = line
        self.save = save
        let value = Self.value(of: line.intent) ?? 0
        _text = State(initialValue: value.formatted(.number.grouping(.never).precision(.fractionLength(0...2))))
        _day = State(initialValue: line.day)
    }

    /// Le nombre d'une ligne, dans l'unité qu'on tape (l'eau en ml). Nil : rien à corriger (jeûne).
    static func value(of intent: BarIntent) -> Double? {
        switch intent {
        case .water(let liters): return liters * 1000
        case .weight(let kg): return kg
        case .steps(let count): return Double(count)
        case .sleep(let hours): return hours
        case .startFast, .endFast, .usualMeal, .startWorkout, .startProgramDay, .choose, .food, .empty: return nil
        }
    }

    private var intent: BarIntent? {
        guard let value = Double(text.replacingOccurrences(of: ",", with: ".").trimmingCharacters(in: .whitespaces)) else { return nil }
        switch line.intent {
        case .water: return (1...10_000).contains(value) ? .water(liters: value / 1000) : nil
        case .weight: return BarParser.weightRange.contains(value) ? .weight(kg: value) : nil
        case .steps: return BarParser.stepsRange.contains(value) ? .steps(Int(value.rounded())) : nil
        case .sleep: return BarParser.sleepRange.contains(value) ? .sleep(hours: value) : nil
        default: return nil
        }
    }

    private var label: LocalizedStringKey {
        switch line.intent {
        case .water: return "bar.edit.water"
        case .steps: return "bar.edit.steps"
        case .sleep: return "bar.edit.sleep"
        default: return "bar.edit.weight"
        }
    }

    private var date: Binding<Date> {
        Binding { context.startOfDay(day) } set: { day = DayKey(date: $0, timeZone: context.timeZone()) }
    }

    var body: some View {
        NavigationStack {
            Form {
                LabeledContent(label) {
                    TextField(label, text: $text)
                        .keyboardType(.decimalPad)
                        .multilineTextAlignment(.trailing)
                }
                DatePicker("bar.edit.day", selection: date, in: ...context.now(), displayedComponents: .date)
                    .environment(\.timeZone, context.timeZone())
            }
            .scrollContentBackground(.hidden)
            .background(.fadioBackground)
            .tint(Color.fadioViolet)
            .navigationTitle(Text("bar.edit.title"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("action.cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("action.done") {
                        guard let intent else { return }
                        var changed = line
                        changed.intent = intent
                        // Un autre jour choisi : « soir » ne veut plus rien dire.
                        if day != line.day { changed.moment = nil }
                        changed.day = day
                        save(changed)
                        dismiss()
                    }
                    .disabled(intent == nil)
                }
            }
        }
        .presentationDetents([.medium])
        .presentationDragIndicator(.visible)
    }
}

/// Exercices, séances, programmes et écrans pendant qu'on écrit, puis la recherche d'aliments.
private struct BarSearchResults: View {
    @Environment(FadioBarModel.self) private var bar
    @Environment(TodayModel.self) private var today
    @Environment(GlobalSearchModel.self) private var search
    @Environment(AppRouter.self) private var router
    let query: String
    let day: DayKey

    var body: some View {
        let found = BarSearch(query: query, search: search)
        ForEach(found.groups, id: \.self) { group in
            switch group {
            case .exercises: hits("today.search.exercises", found.exercises)
            case .sessions: hits("today.search.sessions", found.sessions)
            case .routines: hits("today.search.routines", found.routines)
            case .screens: screens(found.screens)
            case .foods: foods
            }
        }
        if search.isStale {
            Text("today.search.stale")
                .font(.footnote)
                .foregroundStyle(.fadioInk2)
        }
    }

    private func screens(_ items: [AppDestination]) -> some View {
        BarSection(title: "today.search.shortcuts") {
            ForEach(items) { screen in
                if screen.id != items.first?.id { Divider() }
                BarLinkRow(symbol: screen.symbol, color: .fadioViolet, title: screen.title, query: query) {
                    bar.text = ""
                    screen.open(router, today.day)
                }
            }
        }
    }

    private var foods: some View {
        BarSection(title: "bar.search.foods") {
            BarLinkRow(symbol: "fork.knife", color: .fadioCoral, title: String(localized: "bar.search.food \(query)"), detail: dayDetail) {
                Task { await bar.handle(.food(query: query), on: day) }
            }
        }
    }

    private var dayDetail: String? {
        day == today.context.today ? nil : TodayText.dayTitle(day, context: today.context)
    }

    @ViewBuilder
    private func hits(_ title: LocalizedStringKey, _ items: [SearchHit]) -> some View {
        if !items.isEmpty {
            BarSection(title: title) {
                ForEach(items) { hit in
                    if hit.id != items.first?.id { Divider() }
                    Button {
                        hit.open(with: router)
                    } label: {
                        SearchHitRow(hit: hit, query: query, context: today.context)
                            .padding(.vertical, FadioSpacing.s)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }
}

/// Ce que la recherche montre sous la barre, dans l'ordre affiché : la flèche du champ s'en sert aussi.
@MainActor
struct BarSearch {
    let exercises: [SearchHit]
    let sessions: [SearchHit]
    let routines: [SearchHit]
    let screens: [AppDestination]
    let groups: [BarSearchGroup]

    init(query: String, search: GlobalSearchModel) {
        let exercises = Array(search.exerciseHits(for: query).prefix(4))
        let sessions = Array(search.sessionHits(for: query).prefix(3))
        let routines = Array(search.routineHits(for: query).prefix(3))
        // L'écran qui porte exactement ce nom passe devant les autres.
        let matching = AppDestinations.matching(query)
        let named = matching.filter { $0.isNamed(query) }
        let screens = Array((named + matching.filter { !$0.isNamed(query) }).prefix(4))
        var found: Set<BarSearchGroup> = []
        var close: Set<BarSearchGroup> = []
        let data: [(group: BarSearchGroup, items: [SearchHit])] = [(.exercises, exercises), (.sessions, sessions), (.routines, routines)]
        for (group, items) in data where !items.isEmpty {
            found.insert(group)
            if items.contains(where: { search.isClose($0, to: query) }) { close.insert(group) }
        }
        if !screens.isEmpty { found.insert(.screens) }
        if screens.contains(where: { ($0.score(query) ?? 0) >= 2 }) { close.insert(.screens) }
        self.exercises = exercises
        self.sessions = sessions
        self.routines = routines
        self.screens = screens
        groups = BarSearchOrder.groups(found: found, close: close, named: !named.isEmpty)
    }

    /// Ouvre le premier résultat affiché. Faux si ce sont les aliments : la barre lance alors leur recherche.
    func openFirst(with router: AppRouter, day: DayKey) -> Bool {
        let hit: SearchHit?
        switch groups.first {
        case .exercises?: hit = exercises.first
        case .sessions?: hit = sessions.first
        case .routines?: hit = routines.first
        case .screens?:
            guard let screen = screens.first else { return false }
            screen.open(router, day)
            return true
        case .foods?, nil: return false
        }
        guard let hit else { return false }
        hit.open(with: router)
        return true
    }
}

// MARK: - Question

/// La réponse en grand, puis où aller pour en savoir plus.
private struct BarAnswerView: View {
    @Environment(TodayModel.self) private var today
    @Environment(TodayHistoryModel.self) private var history
    @Environment(AppRouter.self) private var router
    let question: BarQuestion

    var body: some View {
        let answer = today.answer(question, weights: history.weights, sessions: history.completedSessions)
        VStack(alignment: .leading, spacing: FadioSpacing.xs) {
            Text(verbatim: title(answer))
                .font(.subheadline)
                .foregroundStyle(.fadioInk2)
            if answer.isEmpty {
                Text("bar.answer.none")
                    .font(.headline)
                    .foregroundStyle(.fadioInk)
            } else {
                Text(verbatim: headline(answer))
                    .font(.largeTitle.weight(.heavy))
                    .foregroundStyle(.fadioInk)
                    .minimumScaleFactor(0.6)
                if let fraction = answer.fraction {
                    FadioProgressBar(progress: fraction, color: color)
                        .accessibilityHidden(true)
                }
                if let detail = detail(answer) {
                    Text(verbatim: detail)
                        .font(.footnote)
                        .foregroundStyle(.fadioInk2)
                }
            }
        }
        .padding(FadioSpacing.m)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.fadioSurface, in: RoundedRectangle(cornerRadius: FadioRadius.card, style: .continuous))
        .accessibilityElement(children: .combine)

        BarSection(title: "bar.answer.more") { links(answer) }
    }

    private var color: Color {
        switch question {
        case .kcal, .lastWorkout: return .fadioCoral
        case .protein, .fat, .weight: return .fadioViolet
        case .carbs, .water: return .fadioSky
        case .steps: return .fadioSuccess
        }
    }

    // MARK: Textes

    private func title(_ answer: BarAnswer) -> String {
        let label = name(answer)
        guard let day = answer.day, question != .lastWorkout else { return label }
        if day == today.context.today { return String(localized: "bar.answer.today \(label)") }
        return label + " · " + TodayText.dayTitle(day, context: today.context)
    }

    private func name(_ answer: BarAnswer) -> String {
        let isLeft = answer.remaining != nil
        switch question {
        case .kcal: return isLeft ? String(localized: "bar.answer.kcal.left") : String(localized: "bar.answer.kcal.done")
        case .protein: return isLeft ? String(localized: "bar.answer.protein.left") : String(localized: "bar.answer.protein.done")
        case .carbs: return isLeft ? String(localized: "bar.answer.carbs.left") : String(localized: "bar.answer.carbs.done")
        case .fat: return isLeft ? String(localized: "bar.answer.fat.left") : String(localized: "bar.answer.fat.done")
        case .water: return isLeft ? String(localized: "bar.answer.water.left") : String(localized: "bar.answer.water.done")
        case .steps: return isLeft ? String(localized: "bar.answer.steps.left") : String(localized: "bar.answer.steps.done")
        case .weight: return String(localized: "bar.answer.weight")
        case .lastWorkout: return String(localized: "bar.answer.lastWorkout")
        }
    }

    private func value(_ number: Double) -> String {
        switch question {
        case .kcal: return TodayText.kcal(number)
        case .protein, .carbs, .fat: return Format.grams(number)
        case .water: return TodayText.volume(number)
        case .steps: return TodayText.steps(number)
        case .weight, .lastWorkout: return Format.kg(number)
        }
    }

    private func headline(_ answer: BarAnswer) -> String {
        if let session = answer.session { return session.name ?? String(localized: "today.widget.workout") }
        return answer.headline.map { value($0) } ?? ""
    }

    private func detail(_ answer: BarAnswer) -> String? {
        if question == .lastWorkout {
            return answer.day.map { TodayText.dayTitle($0, context: today.context) }
        }
        guard let goal = answer.goal, let done = answer.done else { return nil }
        let progress = String(localized: "bar.answer.progress \(value(done)) \(value(goal))")
        return done >= goal ? progress + " · " + String(localized: "bar.answer.reached") : progress
    }

    // MARK: Voir aussi

    @ViewBuilder
    private func links(_ answer: BarAnswer) -> some View {
        switch question {
        case .kcal, .protein, .carbs, .fat:
            BarLinkRow(symbol: "fork.knife", color: .fadioCoral, title: String(localized: "bar.answer.day"),
                       detail: String(localized: "bar.answer.day.detail")) { router.show(.nutrition) }
            Divider()
            goalRow
        case .water:
            BarLinkRow(symbol: "drop.fill", color: .fadioSky, title: String(localized: "today.add.water")) {
                router.present(.today(.water(day: today.day)))
            }
            Divider()
            goalRow
        case .steps:
            BarLinkRow(symbol: "flame.fill", color: .fadioCoral, title: String(localized: "today.search.energy")) {
                router.present(.today(.energy(day: today.day)))
            }
            Divider()
            goalRow
        case .weight:
            BarLinkRow(symbol: "chart.xyaxis.line", color: .fadioViolet, title: String(localized: "bar.answer.weight.history")) {
                router.present(.you(.weightHistory))
            }
            Divider()
            BarLinkRow(symbol: "scalemass.fill", color: .fadioViolet, title: String(localized: "today.add.weight")) {
                router.present(.today(.weight(day: today.day)))
            }
        case .lastWorkout:
            if let session = answer.session {
                BarLinkRow(symbol: "dumbbell.fill", color: .fadioCoral, title: String(localized: "bar.answer.workout.open")) {
                    router.present(.workout(.session(id: session.id)))
                }
                Divider()
            }
            BarLinkRow(symbol: "clock.arrow.circlepath", color: .fadioSky, title: String(localized: "search.history")) {
                router.present(.workout(.history))
            }
        }
    }

    private var goalRow: some View {
        BarLinkRow(symbol: "slider.horizontal.3", color: .fadioViolet, title: String(localized: "bar.answer.goal"),
                   detail: String(localized: "settings.goalPlan.title")) {
            router.present(.settings(.goalPlan))
        }
    }
}
