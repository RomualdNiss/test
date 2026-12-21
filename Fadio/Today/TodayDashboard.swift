import SwiftUI
import FadioFeatures

/// Le tableau de bord d'Aujourd'hui : des widgets de tailles variées sur deux colonnes, réordonnables.
/// L'ordre est gardé sur cet iPhone (`DashboardModel`). En tailles d'accessibilité, tout passe en colonne.
struct TodayDashboard: View {
    @Environment(DashboardModel.self) private var dashboard
    @Environment(TodayModel.self) private var today
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(alignment: .leading, spacing: FadioSpacing.s) {
            if dashboard.isEditing {
                EditBanner()
            }
            if isEmptyDay && !dashboard.isEditing {
                EmptyDayCard()
            }
            ForEach(rows) { row in
                HStack(alignment: .top, spacing: FadioSpacing.s) {
                    ForEach(row.widgets) { widget in
                        cell(widget)
                    }
                }
            }
            if dashboard.isEditing {
                AddWidgetTray()
            } else {
                Button {
                    Haptics.tap()
                    withAnimation(reduceMotion ? nil : FadioMotion.smooth) { dashboard.isEditing = true }
                } label: {
                    Label("today.dashboard.edit", systemImage: "square.and.pencil")
                }
                .buttonStyle(.fadioSecondaryWide)
                .padding(.top, FadioSpacing.xs)
            }
        }
    }

    private var isEmptyDay: Bool {
        today.summary.value?.hasEntry == false && (today.meals.value ?? []).isEmpty
    }

    /// Les lignes de la grille. Hors aujourd'hui, la carte Maintenant n'a rien à dire.
    private var rows: [DashboardRow] {
        let excluded: Set<DashboardWidget> = (today.now == nil && !dashboard.isEditing) ? [.now] : []
        return dashboard.layout.rows(singleColumn: typeSize.isAccessibilitySize, excluding: excluded)
    }

    @ViewBuilder
    private func cell(_ widget: DashboardWidget) -> some View {
        if dashboard.isEditing {
            EditableWidget(widget: widget) {
                DashboardWidgetView(widget: widget)
            }
            .frame(maxWidth: .infinity)
        } else {
            DashboardWidgetView(widget: widget)
                .frame(maxWidth: .infinity)
                .contextMenu {
                    Button {
                        dashboard.isEditing = true
                    } label: {
                        Label("today.dashboard.edit", systemImage: "square.and.pencil")
                    }
                    Button(role: .destructive) {
                        dashboard.hide(widget)
                    } label: {
                        Label("today.dashboard.hide", systemImage: "minus.circle")
                    }
                }
        }
    }
}

/// Un widget, quel qu'il soit.
struct DashboardWidgetView: View {
    let widget: DashboardWidget
    @Environment(TodayModel.self) private var today

    var body: some View {
        switch widget {
        case .energy:
            if let summary = today.summary.value {
                EnergyHeroCard(balance: EnergyBalance(summary: summary), day: today.day)
            }
        case .now:
            if let now = today.now {
                NowCard(item: now)
            } else {
                WidgetPlaceholder(widget: widget)
            }
        case .goals:
            if let summary = today.summary.value {
                DailyGoalsWidget(summary: summary)
            }
        case .macros:
            if let ring = today.ring {
                MacrosWidget(ring: ring)
            }
        case .water: WaterWidget()
        case .steps: StepsWidget()
        case .weight: WeightWidget()
        case .workout: WorkoutWidget()
        case .sleep: SleepWidget()
        case .streaks: StreaksWidget()
        case .journal: DayFeedSection(collapsedCount: 5)
        case .friends: FriendsWidget()
        }
    }
}

// MARK: - Mode édition

private struct EditBanner: View {
    @Environment(DashboardModel.self) private var dashboard
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: FadioSpacing.s) {
            Text("today.dashboard.editHint")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.fadioInk2)
                .frame(maxWidth: .infinity, alignment: .leading)
            Button("today.dashboard.done") {
                Haptics.success()
                withAnimation(reduceMotion ? nil : FadioMotion.smooth) { dashboard.isEditing = false }
            }
            .buttonStyle(.fadioSecondary)
        }
        .padding(FadioSpacing.s)
        .background(Color.fadioViolet.opacity(0.10), in: RoundedRectangle(cornerRadius: FadioRadius.control, style: .continuous))
    }
}

/// Un widget en mode édition : monter, descendre, retirer ; glisser-déposer sur un autre widget.
private struct EditableWidget<Content: View>: View {
    let widget: DashboardWidget
    @ViewBuilder let content: Content
    @Environment(DashboardModel.self) private var dashboard
    @State private var isTargeted = false

    var body: some View {
        let name = TodayText.widgetName(widget)
        VStack(spacing: FadioSpacing.xxs) {
            HStack(spacing: FadioSpacing.xxs) {
                Image(systemName: "line.3.horizontal")
                    .foregroundStyle(.fadioInk3)
                    .accessibilityHidden(true)
                Text(verbatim: name)
                    .font(.caption.weight(.bold))
                    .foregroundStyle(.fadioInk2)
                    .lineLimit(1)
                Spacer(minLength: 0)
                control(symbol: "chevron.up", label: "today.dashboard.moveUp", enabled: dashboard.layout.canMove(widget, by: -1)) {
                    dashboard.move(widget, by: -1)
                }
                control(symbol: "chevron.down", label: "today.dashboard.moveDown", enabled: dashboard.layout.canMove(widget, by: 1)) {
                    dashboard.move(widget, by: 1)
                }
                control(symbol: "minus.circle.fill", label: "today.dashboard.hide", enabled: dashboard.layout.visible.count > 1, tint: .fadioCoralText) {
                    dashboard.hide(widget)
                }
            }
            content
                .allowsHitTesting(false)
                .accessibilityHidden(true)
                .overlay {
                    RoundedRectangle(cornerRadius: FadioRadius.card, style: .continuous)
                        .strokeBorder(isTargeted ? Color.fadioViolet : Color.fadioLine,
                                      style: StrokeStyle(lineWidth: 2, dash: [6, 4]))
                }
        }
        .draggable(widget.rawValue)
        .dropDestination(for: String.self) { items, _ in
            guard let raw = items.first, let dragged = DashboardWidget(rawValue: raw), dragged != widget else { return false }
            Haptics.selection()
            dashboard.move(dragged, to: widget)
            return true
        } isTargeted: { targeted in
            isTargeted = targeted
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Text(verbatim: name))
    }

    private func control(symbol: String, label: LocalizedStringKey, enabled: Bool, tint: Color = .fadioVioletText,
                         action: @escaping () -> Void) -> some View {
        Button {
            Haptics.selection()
            action()
        } label: {
            Image(systemName: symbol)
                .font(.body.weight(.bold))
                .foregroundStyle(tint)
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.3)
        .accessibilityLabel(Text(label))
    }
}

/// Les widgets en réserve, à ajouter d'un tap.
private struct AddWidgetTray: View {
    @Environment(DashboardModel.self) private var dashboard

    var body: some View {
        FadioCard {
            Text("today.dashboard.add")
                .font(.headline)
                .accessibilityAddTraits(.isHeader)
            if dashboard.layout.hidden.isEmpty {
                Text("today.dashboard.allShown")
                    .font(.subheadline)
                    .foregroundStyle(.fadioInk2)
            } else {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: FadioSpacing.xs)], alignment: .leading,
                          spacing: FadioSpacing.xs) {
                    ForEach(dashboard.layout.hidden) { widget in
                        Button {
                            Haptics.tap()
                            dashboard.show(widget)
                        } label: {
                            Label {
                                Text(verbatim: TodayText.widgetName(widget))
                            } icon: {
                                Image(systemName: "plus")
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .buttonStyle(.fadioSecondary)
                        .accessibilityLabel(Text(verbatim: String(localized: "today.dashboard.addNamed \(TodayText.widgetName(widget))")))
                    }
                }
            }
            if dashboard.isCustomized {
                Button("today.dashboard.reset") {
                    dashboard.reset()
                }
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.fadioVioletText)
                .frame(minHeight: 44)
            }
            Text("today.dashboard.footer")
                .font(.caption)
                .foregroundStyle(.fadioInk3)
        }
    }
}

/// Un widget sans contenu ce jour-là (visible en mode édition seulement).
private struct WidgetPlaceholder: View {
    let widget: DashboardWidget

    var body: some View {
        FadioCard {
            Label {
                Text(verbatim: TodayText.widgetName(widget))
            } icon: {
                Image(systemName: TodayText.widgetSymbol(widget))
            }
            .font(.headline)
            .foregroundStyle(.fadioInk2)
        }
    }
}

/// Rien de noté aujourd'hui : un seul bouton pour commencer.
private struct EmptyDayCard: View {
    @Environment(AppRouter.self) private var router

    var body: some View {
        FadioCard(style: .tinted(.fadioViolet)) {
            Text("today.empty.title")
                .font(.headline)
            Text("today.empty.detail")
                .font(.subheadline)
                .foregroundStyle(.fadioInk2)
                .fixedSize(horizontal: false, vertical: true)
            Button {
                router.present(.today(.actions))
            } label: {
                Label("today.empty.action", systemImage: "plus")
            }
            .buttonStyle(.fadioPrimary)
        }
    }
}

// MARK: - En-tête de widget

/// Surtitre d'un widget : pastille, libellé en capitales, chevron facultatif.
struct WidgetCaption: View {
    let title: String
    let symbol: String
    var color: Color = .fadioViolet
    var chevron = false
    var onHero = false

    var body: some View {
        HStack(spacing: FadioSpacing.xs) {
            Image(systemName: symbol)
                .font(.caption.weight(.bold))
                .foregroundStyle(onHero ? Color.white : color)
                .frame(width: 24, height: 24)
                .background((onHero ? Color.white : color).opacity(onHero ? 0.22 : 0.15), in: Circle())
                .accessibilityHidden(true)
            Text(verbatim: title)
                .font(.caption.weight(.bold))
                .textCase(.uppercase)
                .foregroundStyle(onHero ? Color.white.opacity(0.9) : Color.fadioInk2)
                .lineLimit(2)
            Spacer(minLength: 0)
            if chevron {
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(onHero ? Color.white.opacity(0.8) : Color.fadioInk3)
                    .accessibilityHidden(true)
            }
        }
    }
}

// MARK: - Balance énergétique (héros)

/// Le widget héros : restant, consommé, dépensé (métabolisme + activité + digestion), balance.
/// Seul dégradé de l'écran (direction artistique).
struct EnergyHeroCard: View {
    let balance: EnergyBalance
    let day: DayKey
    @Environment(AppRouter.self) private var router
    @Environment(\.dynamicTypeSize) private var typeSize
    @ScaledMetric(relativeTo: .largeTitle) private var ringSize = 104

    var body: some View {
        Button {
            Haptics.tap()
            router.present(.today(.energy(day: day)))
        } label: {
            FadioCard(style: .hero, padding: FadioSpacing.l) {
                WidgetCaption(title: String(localized: "today.widget.energy"), symbol: "flame.fill", chevron: true, onHero: true)
                let layout = typeSize.isAccessibilitySize
                    ? AnyLayout(VStackLayout(alignment: .leading, spacing: FadioSpacing.s))
                    : AnyLayout(HStackLayout(alignment: .center, spacing: FadioSpacing.m))
                layout {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(verbatim: headline)
                            .font(.largeTitle.weight(.heavy).monospacedDigit())
                            .minimumScaleFactor(0.6)
                            .lineLimit(1)
                        Text(verbatim: headlineCaption)
                            .font(.subheadline.weight(.semibold))
                            .opacity(0.9)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    ZStack {
                        Circle().stroke(Color.white.opacity(0.25), lineWidth: 12)
                        Circle()
                            .trim(from: 0, to: balance.eatenProgress)
                            .stroke(Color.white, style: StrokeStyle(lineWidth: 12, lineCap: .round))
                            .rotationEffect(.degrees(-90))
                        VStack(spacing: 0) {
                            Text(verbatim: balance.eatenPercent.map { "\($0) %" } ?? "—")
                                .font(.headline.weight(.heavy).monospacedDigit())
                            Text("today.energy.eatenShort")
                                .font(.caption2.weight(.semibold))
                                .opacity(0.85)
                        }
                    }
                    .frame(width: ringSize, height: ringSize)
                    .padding(6)
                }
                trio
                if let shares = balance.outShares {
                    TodayStackedBar(segments: [
                        TodayBarSegment(id: 0, fraction: shares.base, color: Color.white.opacity(0.55)),
                        TodayBarSegment(id: 1, fraction: shares.active, color: Color.white),
                        TodayBarSegment(id: 2, fraction: shares.tef, color: Color.fadioAmber),
                    ])
                    legend
                }
            }
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("today.widget.energy"))
        .accessibilityValue(Text(verbatim: accessibilityValue))
        .accessibilityHint(Text("today.energy.hint"))
        .accessibilityAddTraits(.isButton)
    }

    private var headline: String {
        if let remaining = balance.remaining { return Format.whole(abs(remaining)) }
        if let eaten = balance.eaten { return Format.whole(eaten) }
        return "—"
    }

    private var headlineCaption: String {
        if let remaining = balance.remaining {
            let goal = balance.goal.map(Format.whole) ?? "—"
            return remaining >= 0 ? String(localized: "today.energy.remainingOf \(goal)") : String(localized: "today.energy.overOf \(goal)")
        }
        if balance.eaten != nil { return String(localized: "today.ring.eaten") }
        return String(localized: "today.ring.empty")
    }

    private var trio: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: FadioSpacing.xs) { trioItems }
            VStack(alignment: .leading, spacing: FadioSpacing.xs) { trioItems }
        }
    }

    @ViewBuilder
    private var trioItems: some View {
        trioItem(balance.eaten.map(Format.whole) ?? "—", "today.energy.eaten")
        trioItem(balance.totalOut.map(Format.whole) ?? "—", "today.energy.out")
        trioItem(balance.balance.map(TodayText.signed) ?? "—", "today.energy.balance")
    }

    private func trioItem(_ value: String, _ label: LocalizedStringKey) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(verbatim: value)
                .font(.title3.weight(.heavy).monospacedDigit())
            Text(label)
                .font(.caption.weight(.semibold))
                .opacity(0.85)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, FadioSpacing.xs)
        .padding(.horizontal, FadioSpacing.s)
        .background(Color.white.opacity(0.16), in: RoundedRectangle(cornerRadius: FadioRadius.control, style: .continuous))
    }

    private var legend: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: FadioSpacing.s) { legendItems }
            VStack(alignment: .leading, spacing: 4) { legendItems }
        }
        .font(.caption.weight(.semibold))
    }

    @ViewBuilder
    private var legendItems: some View {
        legendItem(Color.white.opacity(0.55), String(localized: "today.energy.base \(Format.whole(balance.base ?? 0))"))
        legendItem(Color.white, String(localized: "today.energy.active \(Format.whole(balance.active ?? 0))"))
        legendItem(Color.fadioAmber, String(localized: "today.energy.tef \(Format.whole(balance.tef ?? 0))"))
    }

    private func legendItem(_ color: Color, _ text: String) -> some View {
        HStack(spacing: 4) {
            Circle().fill(color).frame(width: 8, height: 8).accessibilityHidden(true)
            Text(verbatim: text).lineLimit(1)
        }
    }

    private var accessibilityValue: String {
        var parts: [String] = [headline + " " + headlineCaption]
        if let eaten = balance.eaten { parts.append(String(localized: "today.ring.a11y.eaten \(Format.whole(eaten))")) }
        if let out = balance.totalOut { parts.append(String(localized: "today.energy.a11y.out \(Format.whole(out))")) }
        if let value = balance.balance { parts.append(String(localized: "today.energy.a11y.balance \(TodayText.signed(value))")) }
        return parts.joined(separator: ", ")
    }
}

// MARK: - Objectifs du jour

private struct DailyGoalsWidget: View {
    let summary: DaySummary
    @Environment(TodayModel.self) private var today
    @Environment(FadioBarModel.self) private var bar
    @Environment(AppRouter.self) private var router

    var body: some View {
        let goals = DailyGoals.build(summary: summary, extraWater: today.pendingWater[today.day] ?? 0)
        let met = goals.filter(\.isMet).count
        FadioCard {
            HStack {
                WidgetCaption(title: String(localized: "today.widget.goals"), symbol: "target", color: .fadioSuccess)
                Text(verbatim: String(localized: "today.goals.met \(met) \(goals.count)"))
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.fadioInk2)
                    .fixedSize()
            }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 64), spacing: FadioSpacing.xs)], spacing: FadioSpacing.s) {
                ForEach(goals) { goal in
                    GoalTile(goal: goal) { open(goal.kind) }
                }
            }
            if let message = remainingMessage {
                Text(verbatim: message)
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.fadioInk2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if today.isToday && EveningRecap.isEvening(hour: today.context.hour) {
                Button {
                    router.present(.today(.evening(day: today.day)))
                } label: {
                    Label("today.evening.open", systemImage: "moon.stars.fill")
                }
                .buttonStyle(.fadioSecondary)
            }
        }
        .sensoryFeedback(.success, trigger: met)
    }

    private var remainingMessage: String? {
        guard today.isToday else { return nil }
        let left = DailyGoals.remaining(summary: summary, extraWater: today.pendingWater[today.day] ?? 0)
        switch (left.waterLiters, left.steps) {
        case let (water?, steps?):
            return String(localized: "today.goals.left.both \(Format.liters(water)) \(Format.whole(steps))")
        case let (water?, nil):
            return String(localized: "today.goals.left.water \(Format.liters(water))")
        case let (nil, steps?):
            return String(localized: "today.goals.left.steps \(Format.whole(steps))")
        case (nil, nil):
            return String(localized: "today.goals.left.none")
        }
    }

    private func open(_ kind: DailyGoalKind) {
        switch kind {
        case .eaten:
            router.show(.nutrition)
        case .water:
            if today.isToday {
                Haptics.tap()
                Task { await bar.perform(.water(liters: BarParser.glassLiters)) }
            } else {
                router.present(.today(.water(day: today.day)))
            }
        case .active, .balance, .steps:
            router.present(.today(.energy(day: today.day)))
        }
    }
}

/// Une forme qui se remplit : la valeur toujours écrite à côté (règle de contraste).
private struct GoalTile: View {
    let goal: DailyGoal
    let action: () -> Void
    @ScaledMetric(relativeTo: .body) private var size = 48

    var body: some View {
        Button(action: action) {
            VStack(spacing: 4) {
                ZStack {
                    FadioRing(progress: goal.progress, color: goal.isMet ? .fadioSuccess : color, lineWidth: 6)
                    Image(systemName: TodayText.goalSymbol(goal.kind))
                        .font(.footnote.weight(.bold))
                        .foregroundStyle(goal.isMet ? Color.fadioSuccessText : color)
                }
                .frame(width: size, height: size)
                .overlay(alignment: .topTrailing) {
                    if goal.isMet {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(.white, Color.fadioSuccess)
                            .accessibilityHidden(true)
                    }
                }
                Text(verbatim: TodayText.goalValue(goal))
                    .font(.footnote.weight(.heavy).monospacedDigit())
                    .foregroundStyle(.fadioInk)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                Text(verbatim: TodayText.goalName(goal.kind))
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.fadioInk2)
                    .lineLimit(2)
                    .multilineTextAlignment(.center)
            }
            .frame(maxWidth: .infinity, minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: TodayText.goalName(goal.kind)))
        .accessibilityValue(Text(verbatim: accessibilityValue))
        .accessibilityAddTraits(goal.isMet ? [.isButton, .isSelected] : .isButton)
        .accessibilityHint(goal.kind == .water ? Text("today.goals.water.hint") : Text(verbatim: ""))
    }

    private var color: Color {
        switch goal.kind {
        case .eaten, .balance: return .fadioViolet
        case .active: return .fadioCoral
        case .water, .steps: return .fadioSky
        }
    }

    private var accessibilityValue: String {
        let value = TodayText.goalValue(goal)
        let target: String
        if let g = goal.goal {
            target = goal.kind == .water ? Format.liters(g) : (goal.kind == .balance ? TodayText.signed(g) : Format.whole(g))
        } else {
            target = "—"
        }
        let state = goal.isMet ? String(localized: "today.goals.a11y.met") : ""
        return [String(localized: "today.goals.a11y.value \(value) \(target)"), state].filter { !$0.isEmpty }.joined(separator: ", ")
    }
}

// MARK: - Macros

private struct MacrosWidget: View {
    let ring: DayEnergy
    @Environment(AppRouter.self) private var router
    @ScaledMetric(relativeTo: .body) private var size = 64

    var body: some View {
        Button {
            router.show(.nutrition)
        } label: {
            FadioCard {
                WidgetCaption(title: String(localized: "today.widget.macros"), symbol: "fork.knife", color: .fadioCoral, chevron: true)
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .top, spacing: FadioSpacing.s) { items }
                    VStack(alignment: .leading, spacing: FadioSpacing.s) { items }
                }
            }
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityHint(Text("today.macros.hint"))
    }

    @ViewBuilder
    private var items: some View {
        item(.protein, "macro.protein", ring.proteinValue, ring.proteinGoal)
        item(.carbs, "macro.carbs", ring.carbsValue, ring.carbsGoal)
        item(.fat, "macro.fat", ring.fatValue, ring.fatGoal)
    }

    private func item(_ kind: MacroKind, _ name: LocalizedStringKey, _ value: Double?, _ goal: Double?) -> some View {
        let progress: Double = {
            guard let value, let goal, goal > 0 else { return 0 }
            return value / goal
        }()
        return VStack(spacing: 4) {
            ZStack {
                FadioRing(progress: min(progress, 1), color: kind.fill, lineWidth: 8)
                Text(verbatim: "\(Int((progress * 100).rounded())) %")
                    .font(.caption.weight(.heavy).monospacedDigit())
                    .foregroundStyle(.fadioInk)
                    .minimumScaleFactor(0.6)
            }
            .frame(width: size, height: size)
            Text(name)
                .font(.footnote.weight(.bold))
                .foregroundStyle(kind.text)
            Text(verbatim: amount(value, goal))
                .font(.caption.monospacedDigit())
                .foregroundStyle(.fadioInk2)
        }
        .frame(maxWidth: .infinity)
    }

    private func amount(_ value: Double?, _ goal: Double?) -> String {
        switch (value, goal) {
        case let (v?, g?): return "\(Format.grams(v)) / \(Format.grams(g))"
        case let (v?, nil): return Format.grams(v)
        case let (nil, g?): return "— / \(Format.grams(g))"
        default: return "—"
        }
    }
}

// MARK: - Eau

private struct WaterWidget: View {
    @Environment(TodayModel.self) private var today
    @Environment(FadioBarModel.self) private var bar
    @Environment(AppRouter.self) private var router
    @ScaledMetric(relativeTo: .body) private var glassHeight = 64

    var body: some View {
        let goal = today.hydrationGoal
        let liters = today.waterLiters
        FadioCard(style: .tinted(.fadioSky)) {
            Button {
                router.present(.today(.water(day: today.day)))
            } label: {
                VStack(alignment: .leading, spacing: FadioSpacing.xs) {
                    WidgetCaption(title: String(localized: "home.water.title"), symbol: "drop.fill", color: .fadioSky)
                    HStack(alignment: .bottom, spacing: FadioSpacing.s) {
                        TodayWaterGlass(progress: goal.map { $0 > 0 ? liters / $0 : 0 } ?? 0)
                            .frame(height: glassHeight)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(verbatim: Format.liters(liters))
                                .font(.title3.weight(.heavy).monospacedDigit())
                                .foregroundStyle(.fadioInk)
                                .minimumScaleFactor(0.7)
                            if let goal {
                                Text(verbatim: String(localized: "today.water.of \(Format.liters(goal))"))
                                    .font(.caption)
                                    .foregroundStyle(.fadioInk2)
                            }
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .combine)
            .accessibilityHint(Text("today.water.hint"))

            Button {
                Haptics.tap()
                if today.isToday {
                    Task { await bar.perform(.water(liters: BarParser.glassLiters)) }
                } else {
                    Task { await today.logWater(liters: BarParser.glassLiters, on: today.day) }
                }
            } label: {
                Text(verbatim: "+\(Format.liters(BarParser.glassLiters))")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(FadioSecondaryButtonStyle(color: .fadioSky, textColor: .fadioSkyText, expands: true))
            .accessibilityLabel(Text("today.water.add \(Format.liters(BarParser.glassLiters))"))
        }
    }
}

// MARK: - Pas

private struct StepsWidget: View {
    @Environment(TodayModel.self) private var today
    @Environment(AppRouter.self) private var router

    var body: some View {
        let steps = today.entry?.steps ?? 0
        let goal = today.summary.value?.goals?.steps ?? today.settings?.stepGoal
        let progress = goal.map { $0 > 0 ? steps / $0 : 0 } ?? 0
        Button {
            router.present(.today(.energy(day: today.day)))
        } label: {
            FadioCard {
                WidgetCaption(title: String(localized: "today.feed.steps"), symbol: "figure.walk", color: .fadioSky)
                ZStack(alignment: .bottom) {
                    FadioSemiGauge(progress: progress, color: .fadioSky, lineWidth: 10)
                    Text(verbatim: Format.whole(steps))
                        .font(.title3.weight(.heavy).monospacedDigit())
                        .foregroundStyle(.fadioInk)
                        .minimumScaleFactor(0.6)
                        .lineLimit(1)
                }
                if let goal {
                    Text(verbatim: String(localized: "today.steps.of \(Int((progress * 100).rounded())) \(Format.whole(goal))"))
                        .font(.caption)
                        .foregroundStyle(.fadioInk2)
                        .frame(maxWidth: .infinity)
                }
            }
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Poids

private struct WeightWidget: View {
    @Environment(TodayModel.self) private var today
    @Environment(TodayHistoryModel.self) private var history
    @Environment(AppRouter.self) private var router

    var body: some View {
        let todayWeight = today.isToday ? today.weightKg : nil
        let points = history.lastWeekWeights(todayWeight: todayWeight)
        let trend = history.weightTrend(todayWeight: todayWeight)
        let latest = today.weightKg ?? points.last?.kg
        Button {
            if latest == nil {
                router.present(.today(.weight(day: today.day)))
            } else {
                router.present(.today(.weightProjection))
            }
        } label: {
            FadioCard {
                WidgetCaption(title: String(localized: "today.feed.weight"), symbol: "scalemass.fill", color: .fadioViolet, chevron: latest != nil)
                if today.userIssue(for: "weight") != nil {
                    // Discret : une pesée récente semble être une erreur de saisie (détail dans la feuille).
                    Button {
                        router.present(.today(.dataQuality))
                    } label: {
                        Label("today.weight.toCheck", systemImage: "exclamationmark.circle.fill")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(Color.fadioAmberText)
                    }
                    .buttonStyle(.plain)
                    .frame(minHeight: 28)
                }
                if let latest {
                    Text(verbatim: Format.kg(latest))
                        .font(.title3.weight(.heavy).monospacedDigit())
                        .foregroundStyle(.fadioInk)
                    if let trend {
                        Text(verbatim: String(localized: "today.weight.week \(TodayText.signedKg(trend.slopePerWeek))"))
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(trend.slopePerWeek <= 0 ? Color.fadioSuccessText : Color.fadioInk2)
                    }
                    if points.count > 1 {
                        TodaySparkline(values: points.map(\.kg), color: .fadioViolet)
                            .frame(height: 32)
                    }
                } else {
                    Text("today.weight.none")
                        .font(.subheadline)
                        .foregroundStyle(.fadioInk2)
                    Label("today.now.action.weigh", systemImage: "plus")
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(.fadioVioletText)
                }
            }
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Séance du jour

private struct WorkoutWidget: View {
    @Environment(TodayModel.self) private var today
    @Environment(AppRouter.self) private var router

    var body: some View {
        let sessions = (today.sessions.value ?? []).filter { $0.statusValue != .cancelled }
        FadioCard(style: .tinted(.fadioCoral)) {
            WidgetCaption(title: String(localized: "today.widget.workout"), symbol: "dumbbell.fill", color: .fadioCoral)
            if let live = today.inProgressSession {
                title(live.name ?? String(localized: "today.feed.workout"), detail: String(localized: "today.feed.workout.inProgress"))
                Button {
                    router.startWorkout(.resume(sessionId: live.id))
                } label: {
                    Label("today.now.action.resume", systemImage: "play.fill")
                }
                .buttonStyle(.fadioPrimary)
            } else if let planned = today.plannedSession {
                title(planned.name ?? String(localized: "today.feed.workout"), detail: String(localized: "today.feed.workout.planned"))
                if today.isToday {
                    Button {
                        router.startWorkout(.planned(sessionId: planned.id))
                    } label: {
                        Label("today.now.action.start", systemImage: "play.fill")
                    }
                    .buttonStyle(.fadioPrimary)
                } else {
                    Button("today.workout.open") { router.present(.workout(.session(id: planned.id))) }
                        .buttonStyle(.fadioSecondary)
                }
            } else if let done = sessions.first(where: { $0.statusValue == .completed }) {
                title(done.name ?? String(localized: "today.feed.workout"), detail: String(localized: "today.feed.workout.completed"))
                Button("today.workout.open") { router.present(.workout(.session(id: done.id))) }
                    .buttonStyle(.fadioSecondary)
            } else {
                title(String(localized: "today.workout.none"), detail: String(localized: "today.workout.none.detail"))
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: FadioSpacing.xs) { emptyButtons }
                    VStack(alignment: .leading, spacing: FadioSpacing.xs) { emptyButtons }
                }
            }
        }
    }

    @ViewBuilder
    private var emptyButtons: some View {
        if today.isToday {
            Button {
                router.startWorkout(.empty(name: nil))
            } label: {
                Label("today.workout.free", systemImage: "plus")
            }
            .buttonStyle(FadioSecondaryButtonStyle(color: .fadioCoral, textColor: .fadioCoralText))
        }
        Button("today.week.programs.all") { router.show(.training) }
            .buttonStyle(.fadioSecondary)
    }

    private func title(_ text: String, detail: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(verbatim: text)
                .font(.title3.weight(.heavy))
                .foregroundStyle(.fadioInk)
            Text(verbatim: detail)
                .font(.subheadline)
                .foregroundStyle(.fadioInk2)
        }
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Sommeil et récupération

private struct SleepWidget: View {
    @Environment(TodayModel.self) private var today
    @Environment(AppRouter.self) private var router

    var body: some View {
        let entry = today.entry
        Button {
            if entry?.sleepHours == nil {
                router.present(.today(.recovery(day: today.day)))
            } else {
                router.present(.today(.sleepPerformance))
            }
        } label: {
            FadioCard {
                WidgetCaption(title: String(localized: "today.widget.sleep"), symbol: "bed.double.fill", color: .fadioViolet,
                              chevron: entry?.sleepHours != nil)
                if let hours = entry?.sleepHours {
                    Text(verbatim: TodayText.sleepDuration(hours))
                        .font(.title3.weight(.heavy).monospacedDigit())
                        .foregroundStyle(.fadioInk)
                        .minimumScaleFactor(0.7)
                    Text("today.sleep.ofSleep")
                        .font(.caption)
                        .foregroundStyle(.fadioInk2)
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 4) { chips(entry) }
                        VStack(alignment: .leading, spacing: 4) { chips(entry) }
                    }
                } else {
                    Text("today.sleep.none")
                        .font(.subheadline)
                        .foregroundStyle(.fadioInk2)
                    Label("today.recovery.add", systemImage: "plus")
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(.fadioVioletText)
                }
            }
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private func chips(_ entry: DayEntry?) -> some View {
        if let hrv = entry?.hrv {
            chip(String(localized: "today.sleep.hrv \(Format.whole(hrv))"))
        }
        if let hr = entry?.restingHr {
            chip(String(localized: "today.sleep.hr \(Format.whole(hr))"))
        }
    }

    private func chip(_ text: String) -> some View {
        Text(verbatim: text)
            .font(.caption2.weight(.bold).monospacedDigit())
            .foregroundStyle(.fadioVioletText)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(Color.fadioViolet.opacity(0.12), in: Capsule())
    }
}

// MARK: - Séries

private struct StreaksWidget: View {
    @Environment(TodayHistoryModel.self) private var history
    @Environment(AppRouter.self) private var router

    var body: some View {
        let streaks = Array(history.streaks.prefix(3))
        Button {
            router.showProfile()
        } label: {
            FadioCard {
                WidgetCaption(title: String(localized: "today.widget.streaks"), symbol: "flame.fill", color: .fadioAmber, chevron: true)
                if streaks.isEmpty {
                    Text("today.streaks.none")
                        .font(.subheadline)
                        .foregroundStyle(.fadioInk2)
                } else {
                    ForEach(streaks, id: \.key) { streak in
                        HStack(spacing: FadioSpacing.s) {
                            Image(systemName: "flame.fill")
                                .foregroundStyle(.fadioAmber)
                                .accessibilityHidden(true)
                            Text(verbatim: TodayText.streakName(streak.key))
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(.fadioInk)
                            Spacer(minLength: FadioSpacing.xs)
                            Text(verbatim: String(localized: "today.streaks.days \(streak.current ?? 0)"))
                                .font(.subheadline.weight(.heavy).monospacedDigit())
                                .foregroundStyle(.fadioAmberText)
                            if let best = streak.best, best > 0 {
                                Text(verbatim: String(localized: "today.streaks.best \(best)"))
                                    .font(.caption)
                                    .foregroundStyle(.fadioInk3)
                            }
                        }
                        .frame(minHeight: 32)
                        .accessibilityElement(children: .combine)
                    }
                }
            }
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Amis

private struct FriendsWidget: View {
    @Environment(AppRouter.self) private var router
    @Environment(TodayModel.self) private var today

    var body: some View {
        if today.isToday {
            VStack(alignment: .leading, spacing: FadioSpacing.xs) {
                FriendsFeedSection(limit: 2)
                Button {
                    router.show(.social)
                } label: {
                    Label("today.friends.more", systemImage: "person.2.fill")
                }
                .buttonStyle(.fadioSecondaryWide)
            }
        }
    }
}
