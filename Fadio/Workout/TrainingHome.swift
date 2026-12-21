import SwiftUI
import FadioFeatures

/// Les trois parties de l'onglet Entraînement.
enum TrainingSection: String, CaseIterable {
    case program
    case exercises
    case progression
}

/// Onglet Entraînement. Point d'entrée de la coquille : ne pas renommer (lot 3 de la refonte).
///
/// Un sélecteur en tête : Programme (séance du jour, semaine, programmes, dernières séances, outils),
/// Exercices (le catalogue), Progression (charge, volume, courbes et records). Les écrans du domaine
/// s'ouvrent dans la pile de l'onglet.
struct TrainingScreen: View {
    @Environment(\.fadioContext) private var context
    @Environment(AppModel.self) private var app
    @State private var model: TrainingHomeModel?
    @SceneStorage("trainingSection") private var section: TrainingSection = .program

    var body: some View {
        // Le sélecteur est la première ligne du contenu qui défile (et non un encart fixe au-dessus) :
        // sinon iOS ne relie plus le grand titre « Entraînement » au défilement et ne l'affiche pas.
        let picker = AnyView(TrainingSectionPicker(section: $section))
        Group {
            switch section {
            case .program:
                if let model {
                    TrainingContent(model: model, header: picker)
                } else {
                    VStack(spacing: 0) {
                        picker.padding(.horizontal)
                        LoadingStateView()
                    }
                }
            case .exercises:
                ExerciseCatalogView(mode: .browse, embedded: true, header: picker)
            case .progression:
                ProgressionOverviewView(embedded: true, header: picker)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(Color.fadioBackground)
        .navigationTitle(Text("workout.training.title"))
        .navigationBarTitleDisplayMode(.large)
        .navigationDestination(for: WorkoutSheet.self) { WorkoutRouteView(route: $0) }
        .task(id: app.syncGeneration) {
            if model == nil { model = TrainingHomeModel(context: context) }
            await model?.load()
        }
    }
}

private struct TrainingContent: View {
    let model: TrainingHomeModel
    let header: AnyView

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: FadioSpacing.m) {
                header
                if model.isFirstLoad {
                    LoadingStateView()
                        .frame(minHeight: 320)
                } else if model.routines.value == nil, model.weekSessions.value == nil, let error = model.routines.error {
                    ErrorStateView(message: error.userMessage) { await model.load() }
                        .frame(minHeight: 320)
                } else {
                    if model.isStale {
                        Label("workout.offlineData", systemImage: "wifi.slash")
                            .font(.footnote)
                            .foregroundStyle(Color.fadioInk2)
                    }
                    TodayTrainingCard(model: model)
                    WeekProgramCard(model: model)
                    ProgramsLink()
                    RecentSessionsCard(model: model)
                    MoreTrainingCard()
                }
            }
            .padding(.horizontal)
            .padding(.bottom, FadioSpacing.xxl)
        }
        .refreshable { await model.load() }
    }
}

// MARK: Séance du jour

private struct TodayTrainingCard: View {
    let model: TrainingHomeModel

    @Environment(AppRouter.self) private var router
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        FadioCard(style: .hero, padding: FadioSpacing.l) {
            HStack(alignment: .top, spacing: FadioSpacing.s) {
                VStack(alignment: .leading, spacing: FadioSpacing.xxs) {
                    Text(eyebrow)
                        .font(.caption.weight(.bold))
                        .textCase(.uppercase)
                        .opacity(0.85)
                    Text(verbatim: title)
                        .font(.title.weight(.bold))
                        .fixedSize(horizontal: false, vertical: true)
                    if let detail {
                        Text(verbatim: detail)
                            .font(.subheadline.weight(.medium).monospacedDigit())
                            .opacity(0.9)
                    }
                }
                Spacer(minLength: 0)
                if !dynamicTypeSize.isAccessibilitySize {
                    MascotView(pose: .lift, size: 80)
                }
            }
            ViewThatFits(in: .horizontal) {
                HStack(spacing: FadioSpacing.s) { buttons }
                VStack(spacing: FadioSpacing.s) { buttons }
            }
        }
        .accessibilityElement(children: .contain)
    }

    @ViewBuilder
    private var buttons: some View {
        Button(action: start) {
            Label(router.liveWorkout != nil ? LocalizedStringKey("workout.training.resume") : LocalizedStringKey("workout.training.start"),
                  systemImage: "play.fill")
                .font(.headline)
                .frame(maxWidth: .infinity, minHeight: 50)
                .foregroundStyle(Color.fadioVioletText)
                .background(Color.white, in: RoundedRectangle(cornerRadius: FadioRadius.control, style: .continuous))
                // Le fond reste blanc en sombre : le violet doit rester celui du thème clair (sinon lavande sur blanc).
                .environment(\.colorScheme, .light)
        }
        .buttonStyle(.plain)
        NavigationLink(value: WorkoutSheet.express) {
            Label("workout.express.short", systemImage: "bolt.fill")
                .font(.headline)
                .frame(maxWidth: .infinity, minHeight: 50)
                .foregroundStyle(Color.white)
                .background(Color.white.opacity(0.18), in: RoundedRectangle(cornerRadius: FadioRadius.control, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    private var eyebrow: LocalizedStringKey {
        switch model.todayTraining {
        case .inProgress: return "workout.training.inProgress"
        case .planned: return "workout.training.today"
        case .nextRoutineDay: return "workout.training.next"
        case .nothingPlanned: return "workout.training.free"
        }
    }

    private var title: String {
        switch model.todayTraining {
        case .inProgress(let session), .planned(let session):
            return session.name ?? String(localized: "workout.defaultName")
        case .nextRoutineDay(_, let day):
            return day.name ?? String(localized: "workout.defaultName")
        case .nothingPlanned:
            return String(localized: "workout.training.freeTitle")
        }
    }

    private var detail: String? {
        switch model.todayTraining {
        case .nextRoutineDay(let routine, let day):
            let count = day.exercises?.count ?? 0
            return String(localized: "workout.training.dayDetail \(routine.name ?? "") \(count) \(RoutineEstimate.minutes(day))")
        case .planned(let session), .inProgress(let session):
            guard let count = session.exerciseCount, count > 0 else { return nil }
            return String(localized: "workout.training.exercises \(count)")
        case .nothingPlanned:
            return String(localized: "workout.training.freeDetail")
        }
    }

    private func start() {
        Haptics.tap()
        if router.liveWorkout != nil {
            router.expandWorkout()
            return
        }
        switch model.todayTraining {
        case .inProgress(let session):
            router.startWorkout(.resume(sessionId: session.id))
        case .planned(let session):
            router.startWorkout(.planned(sessionId: session.id))
        case .nextRoutineDay(let routine, let day):
            router.startWorkout(.routineDay(routineId: routine.id, dayId: day.id, name: day.name ?? routine.name ?? ""))
        case .nothingPlanned:
            router.startWorkout(.empty(name: nil))
        }
    }
}

// MARK: Semaine

private struct WeekProgramCard: View {
    let model: TrainingHomeModel

    var body: some View {
        let days = model.week
        let counts = model.weekCounts
        FadioCard {
            FadioSectionHeader("workout.training.week") {
                Text("workout.training.weekCount \(counts.done) \(counts.planned)")
                    .font(.subheadline.weight(.semibold).monospacedDigit())
                    .foregroundStyle(Color.fadioInk2)
            }
            HStack(spacing: FadioSpacing.xxs) {
                ForEach(days) { day in
                    WeekDayDot(day: day)
                        .frame(maxWidth: .infinity)
                }
            }
            NavigationLink(value: WorkoutSheet.schedule(routineId: model.currentRoutine?.id)) {
                Label("workout.schedule.title", systemImage: "calendar.badge.plus")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.fadioSecondaryWide)
        }
    }
}

private struct WeekDayDot: View {
    let day: TrainingWeekDay

    @ScaledMetric(relativeTo: .body) private var size: CGFloat = 34

    var body: some View {
        VStack(spacing: FadioSpacing.xxs) {
            Text(verbatim: WorkoutText.weekdayInitial(day.day))
                .font(.caption.weight(day.isToday ? .bold : .regular))
                .foregroundStyle(day.isToday ? Color.fadioVioletText : Color.fadioInk2)
            ZStack {
                Circle()
                    .fill(fill)
                Circle()
                    .stroke(day.isToday ? Color.fadioViolet : Color.clear, lineWidth: 2)
                Image(systemName: Self.symbol(day.state))
                    .font(.caption.weight(.bold))
                    .foregroundStyle(day.state == .rest ? Color.fadioInk3 : Color.white)
            }
            .frame(width: size, height: size)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: WorkoutText.day(day.day)))
        .accessibilityValue(value)
    }

    private var fill: Color {
        switch day.state {
        case .done: return .fadioSuccess
        case .planned: return .fadioViolet
        case .rest: return .fadioTrack
        }
    }

    private static func symbol(_ state: TrainingWeekDay.State) -> String {
        switch state {
        case .done: return "checkmark"
        case .planned: return "dumbbell.fill"
        case .rest: return "moon.zzz.fill"
        }
    }

    private var value: Text {
        switch day.state {
        case .done: return Text("workout.training.day.done \(day.name ?? "")")
        case .planned: return Text("workout.training.day.planned \(day.name ?? "")")
        case .rest: return Text("workout.training.day.rest")
        }
    }
}

// MARK: Sélecteur

private struct TrainingSectionPicker: View {
    @Binding var section: TrainingSection

    var body: some View {
        Picker("workout.training.section", selection: $section) {
            Text("workout.training.section.program").tag(TrainingSection.program)
            Text("workout.training.section.exercises").tag(TrainingSection.exercises)
            Text("workout.training.section.progression").tag(TrainingSection.progression)
        }
        .pickerStyle(.segmented)
        .padding(.vertical, FadioSpacing.xs)
        .sensoryFeedback(.selection, trigger: section)
    }
}

// MARK: Programmes

/// Mes programmes : créer, modifier, planifier.
private struct ProgramsLink: View {
    var body: some View {
        NavigationLink(value: WorkoutSheet.programs) {
            HStack(spacing: FadioSpacing.s) {
                FadioIconBadge(systemName: "list.bullet.rectangle", color: .fadioViolet, size: 36)
                VStack(alignment: .leading, spacing: 2) {
                    Text("workout.programs.title")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Color.fadioInk)
                    Text("workout.programs.subtitle")
                        .font(.caption)
                        .foregroundStyle(Color.fadioInk2)
                }
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(Color.fadioInk3)
                    .accessibilityHidden(true)
            }
            .padding(FadioSpacing.s)
            .frame(maxWidth: .infinity, minHeight: 60, alignment: .leading)
            .background(Color.fadioSurface, in: RoundedRectangle(cornerRadius: FadioRadius.control, style: .continuous))
            .fadioShadow()
        }
        .buttonStyle(.plain)
    }
}

// MARK: Charge et muscles

/// La charge des 7 derniers jours et les muscles les plus travaillés (section Progression).
struct LoadSummaryCard: View {
    let model: TrainingHomeModel

    var body: some View {
        if let load = model.trainingLoad() {
            NavigationLink(value: WorkoutSheet.trainingLoad) {
                FadioCard {
                    FadioSectionHeader("workout.load.title") {
                        Text(LoadText.zone(load.zone))
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(load.zone == .high ? Color.fadioCoralText : (load.zone == .ideal ? Color.fadioSuccessText : Color.fadioSkyText))
                    }
                    HStack(spacing: FadioSpacing.m) {
                        FadioRing(progress: min(1, (load.ratio ?? 0) / 2), color: LoadText.color(load.zone), lineWidth: 8)
                            .frame(width: 64, height: 64)
                            .overlay {
                                Text(verbatim: load.ratio.map { $0.formatted(.number.precision(.fractionLength(1))) } ?? "—")
                                    .font(.subheadline.weight(.bold).monospacedDigit())
                            }
                        VStack(alignment: .leading, spacing: FadioSpacing.xxs) {
                            ForEach(load.muscles.prefix(3)) { muscle in
                                HStack(spacing: FadioSpacing.xs) {
                                    Text(verbatim: WorkoutText.muscle(muscle.muscle))
                                        .font(.caption.weight(.semibold))
                                        .frame(minWidth: 70, alignment: .leading)
                                    FadioProgressBar(progress: load.intensity(of: muscle.muscle), color: .fadioCoral, height: 6)
                                    Text(verbatim: Format.whole(muscle.sets ?? 0))
                                        .font(.caption.monospacedDigit())
                                        .foregroundStyle(Color.fadioInk2)
                                }
                            }
                            if load.muscles.isEmpty {
                                Text("workout.load.muscles.empty")
                                    .font(.caption)
                                    .foregroundStyle(Color.fadioInk2)
                            }
                        }
                    }
                }
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .combine)
            .accessibilityHint(Text("workout.load.hint"))
        }
    }
}

// MARK: Dernières séances

private struct RecentSessionsCard: View {
    let model: TrainingHomeModel

    var body: some View {
        let sessions = model.recent.value ?? []
        FadioCard {
            FadioSectionHeader("workout.training.recent") {
                NavigationLink(value: WorkoutSheet.history) {
                    Text("workout.training.seeAll")
                        .font(.subheadline.weight(.semibold))
                        .frame(minHeight: 44)
                }
            }
            if sessions.isEmpty {
                Text("workout.training.recent.empty")
                    .font(.subheadline)
                    .foregroundStyle(Color.fadioInk2)
            }
            ForEach(sessions) { session in
                NavigationLink(value: WorkoutSheet.session(id: session.id)) {
                    HStack(spacing: FadioSpacing.s) {
                        FadioIconBadge(systemName: "figure.strengthtraining.traditional", color: .fadioCoral, size: 36)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(verbatim: session.name ?? String(localized: "workout.defaultName"))
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(Color.fadioInk)
                            Text(verbatim: line(session))
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(Color.fadioInk2)
                        }
                        Spacer(minLength: 0)
                        Image(systemName: "chevron.right")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(Color.fadioInk3)
                            .accessibilityHidden(true)
                    }
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityElement(children: .combine)
            }
        }
    }

    private func line(_ session: WorkoutSession) -> String {
        var parts: [String] = []
        if let day = session.entryDay { parts.append(WorkoutText.day(day)) }
        if let duration = session.durationSec, duration > 0 { parts.append(WorkoutText.duration(duration)) }
        if let volume = model.volume(ofSession: session.id), volume > 0 { parts.append(WorkoutText.volume(volume)) }
        return parts.joined(separator: " · ")
    }
}

// MARK: Plus

/// Les autres écrans du domaine (rien de l'ancien onglet Semaine ne disparaît).
private struct MoreTrainingCard: View {
    var body: some View {
        FadioCard {
            FadioSectionHeader("workout.training.tools")
            row("workout.load.title", symbol: "gauge.with.dots.needle.33percent", route: .trainingLoad)
            row("workout.duo.title", symbol: "person.2.fill", route: .duo)
            row("workout.plates.title", symbol: "circle.grid.2x1", route: .plates(weightKg: nil))
            row("workout.warmup.title", symbol: "flame", route: .warmup(weightKg: nil))
            row("workout.schedule.title", symbol: "calendar.badge.plus", route: .schedule(routineId: nil))
            row("workout.history.title", symbol: "clock.arrow.circlepath", route: .history)
        }
    }

    private func row(_ title: LocalizedStringKey, symbol: String, route: WorkoutSheet) -> some View {
        NavigationLink(value: route) {
            HStack(spacing: FadioSpacing.s) {
                Image(systemName: symbol)
                    .foregroundStyle(Color.fadioVioletText)
                    .frame(width: 28)
                    .accessibilityHidden(true)
                Text(title)
                    .foregroundStyle(Color.fadioInk)
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(Color.fadioInk3)
                    .accessibilityHidden(true)
            }
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
