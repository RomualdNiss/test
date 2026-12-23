import SwiftUI
import FadioFeatures

/// La vue affichée par Aujourd'hui : la journée (tableau de bord) ou la semaine.
enum TodayRange: String, CaseIterable, Hashable {
    case day, week
}

/// L'onglet Aujourd'hui : en-tête (date, salutation, mascotte, profil), bascule Jour / Semaine,
/// bande des jours, puis le tableau de bord personnalisable.
struct TodayTabView: View {
    @Environment(TodayModel.self) private var today
    @Environment(TodayHistoryModel.self) private var history
    @Environment(FadioBarModel.self) private var bar
    @Environment(AppModel.self) private var app
    @Environment(AppRouter.self) private var router
    @State private var range: TodayRange = .day
    @State private var weekHolder = WeekModelHolder()

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: FadioSpacing.s) {
                TodayHeader(week: range == .week ? weekModel : nil)
                Picker(selection: $range) {
                    Text("today.range.day").tag(TodayRange.day)
                    Text("today.range.week").tag(TodayRange.week)
                } label: {
                    Text("today.range.label")
                }
                .pickerStyle(.segmented)
                .frame(minHeight: 44)
                .onChange(of: range) { Haptics.selection() }

                switch range {
                case .day:
                    DayStrip()
                    dayContent
                case .week:
                    WeekSections(model: weekModel)
                }
            }
            .padding(.horizontal, FadioSpacing.m)
            .padding(.bottom, FadioSpacing.xxl)
            .animation(FadioMotion.snappy, value: range)
        }
        .background(.fadioBackground)
        .navigationTitle(Text(verbatim: TodayText.dayTitle(today.day, context: today.context)))
        .toolbar(.hidden, for: .navigationBar)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            VStack(spacing: 0) {
                TodayUndoToast()
                if range == .day { DashboardDoneBar() }
            }
        }
        .task(id: app.syncGeneration) {
            await today.load()
            await history.load()
        }
        // Un jour ouvert depuis la semaine, le journal ou une notification s'affiche en vue Jour.
        .onChange(of: today.dayRequests) { range = .day }
        .task(id: range) {
            if range == .week { await weekModel.load() }
        }
        .refreshable {
            await today.load()
            await history.load()
            if range == .week { await weekModel.load() }
        }
    }

    private var weekModel: WeekModel {
        weekHolder.model(context: app.context ?? FadioContext.stub())
    }

    /// Le navigateur de jours reste visible pendant le chargement et en cas d'erreur :
    /// un jour passé sans cache hors ligne ne doit pas bloquer le retour à aujourd'hui.
    @ViewBuilder
    private var dayContent: some View {
        if today.summary.value == nil, let error = today.summary.error {
            ErrorStateView(message: error.userMessage) { await today.load() }
                .frame(minHeight: 320)
        } else if today.summary.value == nil {
            TodaySkeleton()
        } else {
            if today.summary.isStale {
                StaleNotice()
            }
            TodayDashboard()
        }
    }
}

// MARK: - En-tête

/// Date, titre, recherche et avatar ; puis la salutation avec la mascotte du moment (la seule de l'écran).
private struct TodayHeader: View {
    /// La semaine affichée, quand la bascule est sur Semaine : le titre suit la semaine, pas le jour choisi avant.
    var week: WeekModel?
    @Environment(TodayModel.self) private var today
    @Environment(AppModel.self) private var app
    @Environment(AppRouter.self) private var router
    @Environment(\.dynamicTypeSize) private var typeSize
    @ScaledMetric(relativeTo: .title) private var mascotSize = 64

    var body: some View {
        VStack(alignment: .leading, spacing: FadioSpacing.s) {
            HStack(alignment: .center, spacing: FadioSpacing.xs) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: subtitle)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.fadioInk2)
                    Text(verbatim: title)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                        .font(.largeTitle.weight(.heavy))
                        .foregroundStyle(.fadioInk)
                        .accessibilityAddTraits(.isHeader)
                }
                Spacer(minLength: FadioSpacing.xs)
                Button {
                    router.show(.search)
                } label: {
                    Image(systemName: "magnifyingglass")
                }
                .buttonStyle(.fadioIcon)
                .accessibilityLabel(Text("search.title"))
                Button {
                    router.showProfile()
                } label: {
                    ProfileAvatar(person: app.youMe)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text("today.profile"))
                .accessibilityIdentifier("today.profile")
            }

            if today.isToday && week == nil {
                let layout = typeSize.isAccessibilitySize
                    ? AnyLayout(VStackLayout(alignment: .leading, spacing: FadioSpacing.xs))
                    : AnyLayout(HStackLayout(alignment: .center, spacing: FadioSpacing.s))
                layout {
                    MascotView(pose: pose.mascot, size: min(mascotSize, 96))
                    VStack(alignment: .leading, spacing: 2) {
                        Text(verbatim: TodayText.greeting(TodayGreeting.at(hour: today.context.hour), name: firstName))
                            .font(.title3.weight(.bold))
                            .foregroundStyle(.fadioInk)
                        Text(verbatim: TodayText.mood(pose))
                            .font(.subheadline)
                            .foregroundStyle(.fadioInk2)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .accessibilityElement(children: .combine)
                }
            }
        }
        .padding(.top, FadioSpacing.xs)
    }

    private var title: String {
        guard let week else { return TodayText.dayTitle(today.day, context: today.context) }
        if week.isCurrentWeek { return String(localized: "today.week.header.current") }
        let last = today.context.weekStart(containing: today.context.today).adding(days: -7)
        return week.weekStart == last ? String(localized: "today.week.header.last") : String(localized: "today.week.header")
    }

    private var subtitle: String {
        guard let week else {
            return TodayText.format(today.day, context: today.context, .dateTime.weekday(.wide).day().month(.wide))
        }
        return TodayText.weekRange(week)
    }

    private var firstName: String? {
        app.profile?.firstName ?? app.profile?.displayName
    }

    private var pose: TodayMascotPose {
        let summary = today.summary.value
        return TodayMascot.pose(TodayMascotInput(
            hour: today.context.hour,
            isOffline: today.summary.isStale,
            isRestDay: today.entry?.restDay == true,
            isEmptyDay: summary != nil && summary?.hasEntry == false,
            now: today.now,
            eatenProgress: today.ring?.fraction ?? 0,
            goalsComplete: summary.map {
                DailyGoalScore(goals: DailyGoals.build(summary: $0, extraWater: today.pendingWater[today.day] ?? 0)).isComplete
            } ?? false
        ))
    }
}

/// L'avatar en haut d'Aujourd'hui : la photo de profil, sinon les initiales sur le violet Fadio.
private struct ProfileAvatar: View {
    let person: PersonRow?

    var body: some View {
        UserAvatar(person: person, size: 40, style: .brand)
            .overlay(Circle().strokeBorder(Color.fadioViolet.opacity(0.35), lineWidth: 2))
            .frame(minWidth: 44, minHeight: 44)
            .contentShape(Circle())
    }
}

// MARK: - Bande des jours

/// La semaine du jour affiché : un tap change de jour, les chevrons changent de semaine.
private struct DayStrip: View {
    @Environment(TodayModel.self) private var today
    @Environment(TodayHistoryModel.self) private var history
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let start = today.context.weekStart(containing: today.day)
        strip(start)
            .modifier(WeekSwipe(previous: { Task { await today.show(today.day.adding(days: -7)) } },
                                next: today.canGoForward
                                    ? { Task { await today.show(min(today.day.adding(days: 7), today.context.today)) } } : nil))
    }

    private func strip(_ start: DayKey) -> some View {
        VStack(spacing: FadioSpacing.xs) {
            HStack(spacing: 2) {
                Button {
                    Haptics.selection()
                    // En très grand texte, la bande n'affiche qu'un jour : les chevrons avancent d'un jour.
                    if typeSize.isAccessibilitySize {
                        Task { await today.previousDay() }
                    } else {
                        Task { await today.show(today.day.adding(days: -7)) }
                    }
                } label: {
                    Image(systemName: "chevron.left")
                        .font(.body.weight(.semibold))
                        .frame(minWidth: 32, minHeight: 44)
                }
                .accessibilityLabel(Text(typeSize.isAccessibilitySize ? LocalizedStringKey("today.nav.previous") : "today.week.nav.previous"))

                if typeSize.isAccessibilitySize {
                    Text(verbatim: TodayText.format(today.day, context: today.context, .dateTime.weekday(.abbreviated).day().month(.abbreviated)))
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                } else {
                    ForEach(0..<7, id: \.self) { offset in
                        dayButton(start.adding(days: offset))
                    }
                }

                Button {
                    Haptics.selection()
                    if typeSize.isAccessibilitySize {
                        Task { await today.nextDay() }
                    } else {
                        Task { await today.show(min(today.day.adding(days: 7), today.context.today)) }
                    }
                } label: {
                    Image(systemName: "chevron.right")
                        .font(.body.weight(.semibold))
                        .frame(minWidth: 32, minHeight: 44)
                }
                .disabled(!today.canGoForward)
                .accessibilityLabel(Text(typeSize.isAccessibilitySize ? LocalizedStringKey("today.nav.next") : "today.week.nav.next"))
            }
            .foregroundStyle(.fadioInk)

            if !today.isToday {
                Button("today.nav.backToToday") {
                    Task { await today.goToToday() }
                }
                .buttonStyle(.fadioSecondary)
            }
        }
    }

    private func dayButton(_ day: DayKey) -> some View {
        let isSelected = day == today.day
        let isFuture = day > today.context.today
        let progress = kcalProgress(day)
        return Button {
            Haptics.selection()
            Task { await today.show(day) }
        } label: {
            VStack(spacing: 4) {
                Text(verbatim: TodayText.format(day, context: today.context, .dateTime.weekday(.narrow)))
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(isSelected ? Color.white.opacity(0.85) : Color.fadioInk3)
                Text(verbatim: "\(day.day)")
                    .font(.subheadline.weight(.heavy).monospacedDigit())
                    .foregroundStyle(isSelected ? Color.white : Color.fadioInk)
                FadioRing(progress: progress, color: isSelected ? Color.white : (progress >= 1 ? Color.fadioSuccess : Color.fadioViolet), lineWidth: 3)
                    .frame(width: 16, height: 16)
                    .opacity(isFuture ? 0.3 : 1)
            }
            .frame(maxWidth: .infinity, minHeight: 64)
            .background(isSelected ? Color.fadioViolet : Color.clear,
                        in: RoundedRectangle(cornerRadius: FadioRadius.control, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(isFuture)
        .accessibilityLabel(Text(verbatim: TodayText.format(day, context: today.context, .dateTime.weekday(.wide).day().month(.wide))))
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    /// Part de l'apport visé mangée ce jour (entrées des 4 semaines ; le jour affiché vient de /days).
    private func kcalProgress(_ day: DayKey) -> Double {
        if day == today.day { return today.ring?.fraction ?? 0 }
        let goal = today.settings?.kcalInGoal ?? today.ring?.goal
        guard let goal, goal > 0 else { return 0 }
        let entry = (history.entries.value ?? []).first { $0.day == day }
        guard let kcal = entry?.kcalIn else { return 0 }
        return min(max(kcal / goal, 0), 1)
    }
}

// MARK: - États

/// La forme du tableau de bord pendant le premier chargement.
private struct TodaySkeleton: View {
    var body: some View {
        VStack(spacing: FadioSpacing.s) {
            FadioCard(style: .plain, padding: FadioSpacing.l) {
                Text(verbatim: "0000 kcal").font(.largeTitle.weight(.heavy))
                Text(verbatim: "000000000000000000000000").font(.subheadline)
                Text(verbatim: "000000000000").font(.subheadline)
            }
            HStack(spacing: FadioSpacing.s) {
                FadioCard { Text(verbatim: "000000").font(.title3); Text(verbatim: "0000000000") }
                FadioCard { Text(verbatim: "000000").font(.title3); Text(verbatim: "0000000000") }
            }
            FadioCard { Text(verbatim: "000000000000000000"); Text(verbatim: "00000000000000000000000000") }
        }
        .fadioSkeleton(true)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("state.loading"))
    }
}

/// Valeurs du cache : le réseau manque, ce qu'on note partira tout seul.
struct StaleNotice: View {
    var body: some View {
        HStack(spacing: FadioSpacing.s) {
            FadioIconBadge(systemName: "icloud.slash", color: .fadioSky, size: 32)
            Text("today.stale")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(.fadioInk2)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(FadioSpacing.s)
        .background(Color.fadioSky.opacity(0.10), in: RoundedRectangle(cornerRadius: FadioRadius.control, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}

/// Une carte du domaine (fond, coins, marges communs).
struct TodayCard<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        FadioCard { content }
    }
}

/// « +0,5 l · Annuler » en bas de l'écran, après un ajout rapide ; les taps suivants s'y cumulent.
struct TodayUndoToast: View {
    @Environment(FadioBarModel.self) private var bar
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Group {
            if let pending = bar.pending {
                HStack(spacing: FadioSpacing.s) {
                    Image(systemName: TodayText.intentSymbol(pending.intent))
                        .foregroundStyle(.fadioSkyText)
                        .accessibilityHidden(true)
                    Text(verbatim: TodayText.sent(pending.intent))
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.fadioInk)
                        .contentTransition(.numericText())
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Button("bar.undo") {
                        Haptics.warning()
                        bar.undo()
                    }
                    .font(.subheadline.weight(.heavy))
                    .foregroundStyle(.fadioVioletText)
                    .frame(minWidth: 44, minHeight: 44)
                }
                .padding(.horizontal, FadioSpacing.m)
                .background(.fadioSurface, in: Capsule())
                .fadioShadow(1.6)
                .padding(.horizontal, FadioSpacing.m)
                .padding(.bottom, FadioSpacing.xs)
                .transition(reduceMotion ? .opacity : .move(edge: .bottom).combined(with: .opacity))
                .accessibilityElement(children: .contain)
            }
        }
        .animation(reduceMotion ? nil : FadioMotion.snappy, value: bar.pending)
    }
}
