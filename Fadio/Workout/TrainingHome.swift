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
                QuickStartRow()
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

// MARK: Démarrer tout de suite

/// En tête de l'onglet : lancer une séance sans rien préparer.
private struct QuickStartRow: View {
    @Environment(AppRouter.self) private var router

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: FadioSpacing.s) { buttons }
            VStack(spacing: FadioSpacing.s) { buttons }
        }
    }

    @ViewBuilder
    private var buttons: some View {
        Button {
            Haptics.tap()
            if router.liveWorkout != nil {
                router.expandWorkout()
            } else {
                router.startWorkout(.empty(name: nil))
            }
        } label: {
            Label(router.liveWorkout != nil ? LocalizedStringKey("workout.training.resume") : LocalizedStringKey("workout.training.free"),
                  systemImage: "play.fill")
                .lineLimit(1)
        }
        .buttonStyle(.fadioPrimary)
        .accessibilityIdentifier("training.free")
        NavigationLink(value: WorkoutSheet.express) {
            Label("workout.express.short", systemImage: "bolt.fill")
                .lineLimit(1)
                .frame(minHeight: 52)
        }
        .buttonStyle(.fadioSecondary)
    }
}

// MARK: Séance du jour

/// Ce qui est vraiment prévu aujourd'hui : la séance en cours ou planifiée, sinon « fait » ou « rien de prévu ».
/// Le jour suivant du programme n'est qu'une suggestion, jamais présenté comme la séance du jour.
private struct TodayTrainingCard: View {
    let model: TrainingHomeModel

    @Environment(AppRouter.self) private var router
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        switch model.todayTraining {
        case .inProgress(let session):
            scheduled(session, eyebrow: "workout.training.inProgress", button: "workout.training.resume") {
                router.startWorkout(.resume(sessionId: session.id))
            }
        case .planned(let session):
            scheduled(session, eyebrow: "workout.training.today", button: "workout.training.start") {
                router.startWorkout(.planned(sessionId: session.id))
            }
        case .nextRoutineDay(let routine, let day):
            unscheduled(next: (routine: routine, day: day))
        case .nothingPlanned:
            unscheduled(next: nil)
        }
    }

    private func scheduled(_ session: WorkoutSession, eyebrow: LocalizedStringKey, button: LocalizedStringKey,
                           start: @escaping () -> Void) -> some View {
        FadioCard(style: .tinted(.fadioCoral), padding: FadioSpacing.l) {
            heading(eyebrow: eyebrow, title: session.name ?? String(localized: "workout.defaultName"),
                    detail: session.exerciseCount.flatMap { $0 > 0 ? String(localized: "workout.training.exercises \($0)") : nil },
                    pose: .lift)
            Button {
                Haptics.tap()
                if router.liveWorkout != nil { router.expandWorkout() } else { start() }
            } label: {
                Label(router.liveWorkout != nil ? LocalizedStringKey("workout.training.resume") : button, systemImage: "play.fill")
            }
            .buttonStyle(FadioSecondaryButtonStyle(color: .fadioCoral, textColor: .fadioCoralText, expands: true))
            .accessibilityIdentifier("training.start")
        }
        .accessibilityElement(children: .contain)
    }

    private func unscheduled(next: (routine: Routine, day: RoutineDay)?) -> some View {
        FadioCard {
            if let done = model.doneToday {
                heading(eyebrow: "workout.training.doneToday", title: done.name ?? String(localized: "workout.defaultName"),
                        detail: String(localized: "workout.training.doneToday.detail"), pose: .celebrate)
            } else {
                heading(eyebrow: "workout.training.today", title: String(localized: "workout.training.freeTitle"),
                        detail: String(localized: next == nil ? "workout.training.freeDetail" : "workout.training.nextDetail"), pose: .rest)
            }
            if let next {
                Button {
                    Haptics.tap()
                    if router.liveWorkout != nil {
                        router.expandWorkout()
                    } else {
                        router.startWorkout(.routineDay(routineId: next.routine.id, dayId: next.day.id,
                                                        name: next.day.name ?? next.routine.name ?? ""))
                    }
                } label: {
                    suggestion(next.routine, next.day)
                }
                .buttonStyle(.plain)
            }
            if next == nil || model.doneToday == nil {
                NavigationLink(value: WorkoutSheet.programs) {
                    Label("workout.training.chooseProgram", systemImage: "list.bullet.rectangle")
                }
                .buttonStyle(.fadioSecondaryWide)
            }
        }
        .accessibilityElement(children: .contain)
    }

    private func heading(eyebrow: LocalizedStringKey, title: String, detail: String?, pose: MascotPose) -> some View {
        HStack(alignment: .top, spacing: FadioSpacing.s) {
            VStack(alignment: .leading, spacing: FadioSpacing.xxs) {
                Text(eyebrow)
                    .font(.caption.weight(.bold))
                    .textCase(.uppercase)
                    .foregroundStyle(Color.fadioInk2)
                Text(verbatim: title)
                    .font(.title2.weight(.bold))
                    .foregroundStyle(Color.fadioInk)
                    .fixedSize(horizontal: false, vertical: true)
                if let detail {
                    Text(verbatim: detail)
                        .font(.subheadline.monospacedDigit())
                        .foregroundStyle(Color.fadioInk2)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .accessibilityElement(children: .combine)
            Spacer(minLength: 0)
            if !dynamicTypeSize.isAccessibilitySize {
                MascotView(pose: pose, size: 72)
            }
        }
    }

    /// « Prochaine séance du programme : Push », à démarrer en un appui.
    private func suggestion(_ routine: Routine, _ day: RoutineDay) -> some View {
        HStack(spacing: FadioSpacing.s) {
            FadioIconBadge(systemName: "dumbbell.fill", color: .fadioCoral, size: 36)
            VStack(alignment: .leading, spacing: 2) {
                Text("workout.training.next")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Color.fadioInk2)
                Text(verbatim: day.name ?? String(localized: "workout.defaultName"))
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(Color.fadioInk)
                Text(verbatim: String(localized: "workout.training.dayDetail \(routine.name ?? "") \(day.exercises?.count ?? 0) \(RoutineEstimate.minutes(day))"))
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(Color.fadioInk2)
            }
            .multilineTextAlignment(.leading)
            Spacer(minLength: 0)
            Image(systemName: "play.circle.fill")
                .font(.title)
                .foregroundStyle(Color.fadioCoral)
                .accessibilityHidden(true)
        }
        .padding(FadioSpacing.s)
        .frame(maxWidth: .infinity, minHeight: 60, alignment: .leading)
        .background(Color.fadioSurface2, in: RoundedRectangle(cornerRadius: FadioRadius.control, style: .continuous))
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityHint(Text("workout.training.start"))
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

/// Les outils de la salle. Planifier est dans la semaine, l'historique dans les dernières séances, la charge dans Progression.
private struct MoreTrainingCard: View {
    var body: some View {
        FadioCard {
            FadioSectionHeader("workout.training.tools")
            row("workout.duo.title", symbol: "person.2.fill", route: .duo)
            row("workout.plates.title", symbol: "circle.grid.2x1", route: .plates(weightKg: nil))
            row("workout.warmup.title", symbol: "flame", route: .warmup(weightKg: nil))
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
