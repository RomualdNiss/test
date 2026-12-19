import SwiftUI
import Charts
import FadioFeatures

// Les outils de l'onglet Entraînement (refonte, lot 3) : disques, échauffement, activités, séance express,
// séance à deux, charge d'entraînement, progression, remplacement d'exercice.

// MARK: Disques

/// Le calculateur de disques : la charge visée, la barre, et les disques de chaque côté.
struct PlateCalculatorView: View {
    let initialWeightKg: Double?

    @AppStorage("workoutPlatesAvailable") private var platesText = PlateCalculator.encode(PlateCalculator.standardPlates)
    @AppStorage("workoutPlatesBar") private var barKg: Double = 20
    @State private var targetKg: Double = 60
    @State private var started = false

    var body: some View {
        let calculator = PlateCalculator(barKg: barKg, plates: PlateCalculator.decode(platesText))
        let loading = calculator.loading(for: targetKg)
        ScrollView {
            VStack(alignment: .leading, spacing: FadioSpacing.m) {
                FadioCard {
                    FadioSectionHeader("workout.plates.target")
                    WeightStepper(valueKg: $targetKg, step: 2.5, range: 0...400)
                    Picker("workout.plates.bar", selection: $barKg) {
                        ForEach(PlateCalculator.bars, id: \.self) { bar in
                            Text(verbatim: Format.kg(bar)).tag(bar)
                        }
                    }
                    .pickerStyle(.segmented)
                    .accessibilityLabel(Text("workout.plates.bar"))
                }

                FadioCard {
                    FadioSectionHeader("workout.plates.perSide")
                    BarbellDrawing(plates: loading.perSide)
                        .frame(height: 120)
                        .accessibilityHidden(true)
                    if loading.perSide.isEmpty {
                        Text("workout.plates.emptyBar")
                            .foregroundStyle(Color.fadioInk2)
                    } else {
                        Text(verbatim: loading.perSide.map(Format.kg).joined(separator: " + "))
                            .font(.title3.weight(.bold).monospacedDigit())
                            .accessibilityLabel(Text("workout.plates.perSide.a11y \(loading.perSide.map(Format.kg).joined(separator: ", "))"))
                    }
                    if !loading.isExact {
                        Label {
                            Text("workout.plates.closest \(Format.kg(loading.totalKg))")
                        } icon: {
                            Image(systemName: "exclamationmark.triangle.fill")
                        }
                        .font(.subheadline)
                        .foregroundStyle(Color.fadioAmberText)
                    }
                }

                FadioCard {
                    FadioSectionHeader("workout.plates.available")
                    ForEach(PlateCalculator.standardPlates, id: \.self) { plate in
                        Toggle(isOn: availability(plate)) {
                            Text(verbatim: Format.kg(plate))
                                .monospacedDigit()
                        }
                        .tint(Color.fadioViolet)
                        .frame(minHeight: 44)
                    }
                }
            }
            .padding()
        }
        .background(Color.fadioBackground)
        .navigationTitle("workout.plates.title")
        .onAppear {
            guard !started else { return }
            started = true
            if let initialWeightKg, initialWeightKg > 0 { targetKg = initialWeightKg }
        }
    }

    private func availability(_ plate: Double) -> Binding<Bool> {
        Binding(get: { PlateCalculator.decode(platesText).contains(plate) },
                set: { isOn in
                    var list = PlateCalculator.decode(platesText).filter { $0 != plate }
                    if isOn { list.append(plate) }
                    // Au moins un disque : sinon on revient à la liste du commerce.
                    platesText = PlateCalculator.encode(list.isEmpty ? PlateCalculator.standardPlates : list)
                })
    }
}

/// Un côté de barre chargé : les disques, du plus lourd (contre la butée) au plus léger.
private struct BarbellDrawing: View {
    let plates: [Double]

    var body: some View {
        GeometryReader { geometry in
            let height = geometry.size.height
            HStack(spacing: 2) {
                Rectangle()
                    .fill(Color.fadioInk3)
                    .frame(width: 18, height: height * 0.14)
                RoundedRectangle(cornerRadius: 2)
                    .fill(Color.fadioInk2)
                    .frame(width: 8, height: height * 0.3)
                ForEach(Array(plates.enumerated()), id: \.offset) { item in
                    RoundedRectangle(cornerRadius: 4, style: .continuous)
                        .fill(Self.color(item.element))
                        .frame(width: Self.thickness(item.element), height: height * Self.heightRatio(item.element))
                }
                Rectangle()
                    .fill(Color.fadioInk3)
                    .frame(height: height * 0.14)
            }
            .frame(maxHeight: .infinity)
        }
    }

    private static func color(_ plate: Double) -> Color {
        switch plate {
        case 25...: return .fadioCoral
        case 20..<25: return .fadioSky
        case 15..<20: return .fadioAmber
        case 10..<15: return .fadioSuccess
        default: return .fadioViolet
        }
    }

    private static func heightRatio(_ plate: Double) -> Double { plate >= 10 ? 1 : (plate >= 5 ? 0.7 : 0.5) }

    private static func thickness(_ plate: Double) -> CGFloat { plate >= 15 ? 16 : (plate >= 5 ? 12 : 8) }
}

/// Un poids réglable par pas, avec saisie, pour les outils (disques, échauffement).
struct WeightStepper: View {
    @Binding var valueKg: Double
    let step: Double
    let range: ClosedRange<Double>

    @ScaledMetric(relativeTo: .largeTitle) private var size: CGFloat = 44

    var body: some View {
        HStack(spacing: FadioSpacing.s) {
            stepButton("minus", delta: -step)
            Text(verbatim: Format.kg(valueKg))
                .font(.system(size: size, weight: .bold, design: .rounded))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.5)
                .frame(maxWidth: .infinity)
            stepButton("plus", delta: step)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("workout.weight"))
        .accessibilityValue(Text(verbatim: Format.kg(valueKg)))
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: change(step)
            case .decrement: change(-step)
            @unknown default: break
            }
        }
    }

    private func stepButton(_ symbol: String, delta: Double) -> some View {
        Button {
            change(delta)
        } label: {
            Image(systemName: symbol)
                .font(.title2.weight(.bold))
                .frame(width: 56, height: 52)
        }
        .buttonStyle(.fadioSecondary)
        .buttonRepeatBehavior(.enabled)
    }

    private func change(_ delta: Double) {
        valueKg = min(range.upperBound, max(range.lowerBound, valueKg + delta))
        Haptics.selection()
    }
}

// MARK: Échauffement

/// L'échauffement d'une charge de travail : 40 % × 10, 60 % × 6, 80 % × 3.
struct WarmupView: View {
    let initialWeightKg: Double?

    @State private var workingKg: Double = 60
    @State private var usesDumbbells = false
    @State private var started = false

    var body: some View {
        let steps = WarmupPlan.steps(forWorkingWeight: workingKg, increment: usesDumbbells ? 2 : 2.5,
                                     minimumKg: usesDumbbells ? 0 : 20)
        ScrollView {
            VStack(alignment: .leading, spacing: FadioSpacing.m) {
                FadioCard {
                    FadioSectionHeader("workout.warmup.working")
                    WeightStepper(valueKg: $workingKg, step: usesDumbbells ? 2 : 2.5, range: 0...400)
                    Toggle("workout.warmup.dumbbells", isOn: $usesDumbbells)
                        .tint(Color.fadioViolet)
                        .frame(minHeight: 44)
                }
                FadioCard {
                    FadioSectionHeader("workout.warmup.steps")
                    if steps.isEmpty {
                        Text("workout.warmup.none")
                            .foregroundStyle(Color.fadioInk2)
                    }
                    ForEach(Array(steps.enumerated()), id: \.offset) { item in
                        HStack {
                            Text(verbatim: "\(Int((item.element.fraction * 100).rounded())) %")
                                .font(.subheadline.weight(.bold).monospacedDigit())
                                .foregroundStyle(Color.fadioVioletText)
                                .frame(minWidth: 52, alignment: .leading)
                            Text(verbatim: WorkoutText.setLine(weightKg: item.element.weightKg, reps: item.element.reps))
                                .font(.title3.weight(.semibold).monospacedDigit())
                            Spacer()
                            Text("workout.warmup.rest \(Int(item.element.restSec))")
                                .font(.caption)
                                .foregroundStyle(Color.fadioInk2)
                        }
                        .frame(minHeight: 44)
                        .accessibilityElement(children: .combine)
                    }
                    HStack {
                        Label("workout.warmup.then", systemImage: "flame.fill")
                            .foregroundStyle(Color.fadioCoralText)
                        Spacer()
                        Text(verbatim: Format.kg(workingKg))
                            .font(.title3.weight(.bold).monospacedDigit())
                    }
                    .frame(minHeight: 44)
                    .accessibilityElement(children: .combine)
                }
                NavigationLink(value: WorkoutSheet.plates(weightKg: workingKg)) {
                    Label("workout.plates.title", systemImage: "circle.grid.2x1")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.fadioSecondaryWide)
            }
            .padding()
        }
        .background(Color.fadioBackground)
        .navigationTitle("workout.warmup.title")
        .onAppear {
            guard !started else { return }
            started = true
            if let initialWeightKg, initialWeightKg > 0 { workingKg = initialWeightKg }
        }
    }
}

// MARK: Activités

/// Une activité hors salle (escalade, padel…) : dépense estimée (MET × poids × durée), ajoutée à la journée.
struct ActivitiesView: View {
    @Environment(\.fadioContext) private var context
    @Environment(AppModel.self) private var app
    @State private var selected: ActivityPreset = ActivityPreset.common[0]
    @State private var minutes: Double = 60
    @State private var added = false
    @State private var isSaving = false

    var body: some View {
        let weight = app.profile?.currentWeightKg ?? 70
        let kcal = selected.kcal(minutes: minutes, weightKg: weight)
        ScrollView {
            VStack(alignment: .leading, spacing: FadioSpacing.m) {
                FadioCard {
                    FadioSectionHeader("workout.activities.pick")
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 140), spacing: FadioSpacing.xs)], spacing: FadioSpacing.xs) {
                        ForEach(ActivityPreset.common) { preset in
                            Button {
                                selected = preset
                                added = false
                                Haptics.selection()
                            } label: {
                                Label {
                                    Text(verbatim: Self.name(preset.key))
                                } icon: {
                                    Image(systemName: Self.symbol(preset.key))
                                }
                                .frame(maxWidth: .infinity, minHeight: 44)
                            }
                            .buttonStyle(.fadioSecondary)
                            .overlay {
                                if preset == selected {
                                    RoundedRectangle(cornerRadius: FadioRadius.control, style: .continuous)
                                        .stroke(Color.fadioViolet, lineWidth: 2)
                                }
                            }
                            .accessibilityAddTraits(preset == selected ? .isSelected : [])
                        }
                    }
                }
                FadioCard {
                    FadioSectionHeader("workout.activities.duration")
                    Stepper(value: $minutes, in: 5...300, step: 5) {
                        Text("workout.activities.minutes \(Int(minutes))")
                            .font(.title3.weight(.semibold).monospacedDigit())
                    }
                    .frame(minHeight: 44)
                }
                FadioCard(style: .tinted(.fadioCoral)) {
                    Text("workout.activities.estimate")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Color.fadioInk2)
                    Text("workout.activities.kcal \(kcal)")
                        .font(.system(.largeTitle, design: .rounded).weight(.bold).monospacedDigit())
                        .foregroundStyle(Color.fadioCoralText)
                    Text("workout.activities.method \(Format.kg(weight))")
                        .font(.caption)
                        .foregroundStyle(Color.fadioInk2)
                }
                Button {
                    Task { await add(kcal: kcal) }
                } label: {
                    Label(added ? LocalizedStringKey("workout.activities.added") : LocalizedStringKey("workout.activities.add"),
                          systemImage: Self.addSymbol(added: added))
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.fadioPrimary)
                .disabled(added || isSaving)
            }
            .padding()
        }
        .background(Color.fadioBackground)
        .navigationTitle("workout.activities.title")
    }

    private func add(kcal: Int) async {
        isSaving = true
        defer { isSaving = false }
        let log = QuickLog.session(durationMin: minutes, kcal: Double(kcal), label: Self.name(selected.key), on: context.today)
        guard let request = try? Endpoints.quickLog(log) else { return }
        _ = try? await context.writer.enqueue(request, label: Self.name(selected.key))
        added = true
        Haptics.success()
    }

    static func addSymbol(added: Bool) -> String {
        added ? "checkmark.circle.fill" : "plus.circle.fill"
    }

    static func name(_ key: String) -> String {
        switch key {
        case "climbing": return String(localized: "workout.activities.climbing")
        case "padel": return String(localized: "workout.activities.padel")
        case "cycling": return String(localized: "workout.activities.cycling")
        case "running": return String(localized: "workout.activities.running")
        case "yoga": return String(localized: "workout.activities.yoga")
        case "swimming": return String(localized: "workout.activities.swimming")
        case "walking": return String(localized: "workout.activities.walking")
        case "hiit": return String(localized: "workout.activities.hiit")
        default: return key
        }
    }

    static func symbol(_ key: String) -> String {
        switch key {
        case "climbing": return "figure.climbing"
        case "padel": return "figure.racquetball"
        case "cycling": return "figure.outdoor.cycle"
        case "running": return "figure.run"
        case "yoga": return "figure.yoga"
        case "swimming": return "figure.pool.swim"
        case "walking": return "figure.walk"
        default: return "figure.highintensity.intervaltraining"
        }
    }
}

// MARK: Séance express

/// La séance express : l'essentiel d'un jour de programme en 15, 25 ou 35 minutes.
struct ExpressWorkoutView: View {
    @Environment(\.fadioContext) private var context
    @Environment(AppModel.self) private var app
    @Environment(AppRouter.self) private var router
    @State private var center = WorkoutCenter.shared
    @State private var home: TrainingHomeModel?
    @State private var duration: ExpressDuration = .medium
    @State private var crowded = false
    @State private var dayID: String?

    var body: some View {
        Group {
            if let home {
                content(home)
            } else {
                LoadingStateView()
            }
        }
        .background(Color.fadioBackground)
        .navigationTitle("workout.express.title")
        .task(id: app.syncGeneration) {
            if home == nil { home = TrainingHomeModel(context: context) }
            await home?.load()
            if center.catalog?.all.isEmpty ?? false { await center.catalog?.refresh() }
        }
    }

    @ViewBuilder
    private func content(_ home: TrainingHomeModel) -> some View {
        let days = home.currentRoutine?.sortedDays.filter { !($0.exercises ?? []).isEmpty } ?? []
        let day = days.first { $0.id == dayID } ?? defaultDay(home, days)
        let plan = day.map { ExpressWorkout.plan(from: $0, duration: duration, crowdedGym: crowded, catalog: center.catalog?.all ?? []) } ?? []
        ScrollView {
            VStack(alignment: .leading, spacing: FadioSpacing.m) {
                FadioCard {
                    FadioSectionHeader("workout.express.time")
                    Picker("workout.express.time", selection: $duration) {
                        ForEach(ExpressDuration.allCases, id: \.self) { item in
                            Text("workout.express.minutes \(item.rawValue)").tag(item)
                        }
                    }
                    .pickerStyle(.segmented)
                    Toggle(isOn: $crowded) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("workout.express.crowded")
                            Text("workout.express.crowded.detail")
                                .font(.caption)
                                .foregroundStyle(Color.fadioInk2)
                        }
                    }
                    .tint(Color.fadioViolet)
                    .frame(minHeight: 44)
                }
                if days.isEmpty {
                    FadioCard {
                        Text("workout.express.noProgram")
                            .foregroundStyle(Color.fadioInk2)
                        NavigationLink(value: WorkoutSheet.programs) {
                            Text("workout.programs.title").frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.fadioSecondaryWide)
                    }
                } else {
                    FadioCard {
                        FadioSectionHeader("workout.express.day")
                        Picker("workout.express.day", selection: Binding(get: { day?.id ?? "" }, set: { dayID = $0 })) {
                            ForEach(days) { item in
                                Text(verbatim: item.name ?? String(localized: "workout.defaultName")).tag(item.id)
                            }
                        }
                        .pickerStyle(.menu)
                    }
                    FadioCard {
                        FadioSectionHeader("workout.express.plan") {
                            Text("workout.express.estimate \(ExpressWorkout.estimatedMinutes(plan))")
                                .font(.subheadline.weight(.semibold).monospacedDigit())
                                .foregroundStyle(Color.fadioVioletText)
                        }
                        ForEach(Array(plan.enumerated()), id: \.offset) { entry in
                            let item = entry.element
                            HStack {
                                if item.supersetGroup != nil {
                                    Image(systemName: "link")
                                        .foregroundStyle(Color.fadioSkyText)
                                        .accessibilityLabel(Text("workout.superset"))
                                }
                                Text(verbatim: item.name)
                                    .font(.body.weight(.medium))
                                Spacer()
                                Text(verbatim: WorkoutText.target(item.target) ?? "")
                                    .font(.subheadline.monospacedDigit())
                                    .foregroundStyle(Color.fadioInk2)
                            }
                            .frame(minHeight: 44)
                            .accessibilityElement(children: .combine)
                        }
                        Text("workout.express.rest \(Int(ExpressWorkout.restCap))")
                            .font(.caption)
                            .foregroundStyle(Color.fadioInk2)
                    }
                    Button {
                        start(plan, name: day?.name)
                    } label: {
                        Label("workout.express.start", systemImage: "bolt.fill")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.fadioPrimary)
                    .disabled(plan.isEmpty)
                }
            }
            .padding()
        }
    }

    private func defaultDay(_ home: TrainingHomeModel, _ days: [RoutineDay]) -> RoutineDay? {
        if case .nextRoutineDay(_, let next) = home.todayTraining { return next }
        return days.first
    }

    private func start(_ plan: [LivePlanItem], name: String?) {
        let title = String(localized: "workout.express.sessionName \(name ?? String(localized: "workout.defaultName"))")
        Task {
            await center.configure(model: app)
            center.engine?.pendingPlan = plan
            router.startWorkout(.empty(name: title))
        }
    }
}

// MARK: Séance à deux

/// Garde les réglages locaux de la séance dans UserDefaults.
final class UserDefaultsWorkoutStore: WorkoutLocalStoring, @unchecked Sendable {
    static let shared = UserDefaultsWorkoutStore()

    func data(for key: String) -> Data? { UserDefaults.standard.data(forKey: key) }

    func set(_ data: Data?, for key: String) {
        if let data {
            UserDefaults.standard.set(data, forKey: key)
        } else {
            UserDefaults.standard.removeObject(forKey: key)
        }
    }
}

/// La séance à deux : même programme, charges de chacun. Rien n'est partagé : tout reste sur cet iPhone.
struct DuoWorkoutView: View {
    @Environment(\.fadioContext) private var context
    @Environment(AppModel.self) private var app
    @Environment(AppRouter.self) private var router
    @State private var programs: ProgramsModel?
    @State private var memory = WorkoutLocalMemory(store: UserDefaultsWorkoutStore.shared)
    @State private var duo = DuoWorkout()
    @State private var loaded = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: FadioSpacing.m) {
                FadioCard(style: .tinted(.fadioSky)) {
                    Label("workout.duo.local", systemImage: "iphone")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Color.fadioSkyText)
                    Text("workout.duo.local.detail")
                        .font(.caption)
                        .foregroundStyle(Color.fadioInk2)
                }
                FadioCard {
                    FadioSectionHeader("workout.duo.partner")
                    TextField("workout.duo.partner.placeholder", text: $duo.partnerName)
                        .textFieldStyle(.roundedBorder)
                        .textContentType(.name)
                }
                if let routine = programs?.visible.first {
                    let days = routine.sortedDays.filter { !($0.exercises ?? []).isEmpty }
                    let day = days.first { $0.id == duo.dayId } ?? days.first
                    FadioCard {
                        FadioSectionHeader("workout.express.day")
                        Picker("workout.express.day", selection: Binding(get: { day?.id ?? "" }, set: { duo.dayId = $0; duo.routineId = routine.id })) {
                            ForEach(days) { item in
                                Text(verbatim: item.name ?? String(localized: "workout.defaultName")).tag(item.id)
                            }
                        }
                        .pickerStyle(.menu)
                    }
                    if let day {
                        FadioCard {
                            FadioSectionHeader("workout.duo.loads")
                            ForEach(day.sortedExercises) { item in
                                if let exerciseId = item.exerciseId {
                                    VStack(alignment: .leading, spacing: FadioSpacing.xxs) {
                                        Text(verbatim: item.displayName ?? "—")
                                            .font(.subheadline.weight(.semibold))
                                        TextField("workout.duo.load.placeholder", text: loadBinding(exerciseId))
                                            .textFieldStyle(.roundedBorder)
                                            .accessibilityLabel(Text("workout.duo.load.a11y \(item.displayName ?? "")"))
                                    }
                                    .frame(minHeight: 44)
                                }
                            }
                        }
                        Button {
                            memory.duo = duo
                            router.startWorkout(.routineDay(routineId: routine.id, dayId: day.id,
                                                            name: String(localized: "workout.duo.sessionName \(day.name ?? "") \(duo.partnerName)")))
                        } label: {
                            Label("workout.duo.start", systemImage: "person.2.fill")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.fadioPrimary)
                        .disabled(!duo.hasPartner)
                    }
                } else if programs != nil {
                    FadioCard {
                        Text("workout.express.noProgram")
                            .foregroundStyle(Color.fadioInk2)
                    }
                }
                if duo.hasPartner {
                    Button("workout.duo.reset", role: .destructive) {
                        memory.resetDuo()
                        duo = DuoWorkout()
                    }
                    .frame(maxWidth: .infinity, minHeight: 44)
                }
            }
            .padding()
        }
        .background(Color.fadioBackground)
        .navigationTitle("workout.duo.title")
        .onAppear {
            guard !loaded else { return }
            loaded = true
            duo = memory.duo
        }
        .onDisappear { memory.duo = duo }
        .task(id: app.syncGeneration) {
            if programs == nil { programs = ProgramsModel(context: context) }
            await programs?.load()
        }
    }

    private func loadBinding(_ exerciseId: String) -> Binding<String> {
        Binding(get: { duo.partnerLoads[exerciseId] ?? "" }, set: { duo.partnerLoads[exerciseId] = $0 })
    }
}

// MARK: Charge d'entraînement

/// La charge : 7 derniers jours face à la moyenne des 28, volume par semaine, muscles, cardio.
struct TrainingLoadView: View {
    @Environment(\.fadioContext) private var context
    @Environment(AppModel.self) private var app
    @State private var model: TrainingHomeModel?
    @State private var metric: LoadMetric = .volume

    var body: some View {
        Group {
            if let model {
                content(model)
            } else {
                LoadingStateView()
            }
        }
        .background(Color.fadioBackground)
        .navigationTitle("workout.load.title")
        .task(id: app.syncGeneration) {
            if model == nil { model = TrainingHomeModel(context: context) }
            await model?.load()
        }
    }

    @ViewBuilder
    private func content(_ model: TrainingHomeModel) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: FadioSpacing.m) {
                Picker("workout.load.metric", selection: $metric) {
                    Text("workout.load.metric.volume").tag(LoadMetric.volume)
                    Text("workout.load.metric.reps").tag(LoadMetric.reps)
                    Text("workout.load.metric.duration").tag(LoadMetric.duration)
                }
                .pickerStyle(.segmented)
                if model.loadSummary.isStale {
                    Label("workout.offlineData", systemImage: "wifi.slash")
                        .font(.footnote)
                        .foregroundStyle(Color.fadioInk2)
                }
                if let load = model.trainingLoad(metric: metric) {
                    LoadRatioCard(load: load, metric: metric)
                    WeeklyVolumeCard(series: model.weeklyVolume(metric: metric), metric: metric)
                    MuscleLoadCard(load: load)
                    if !load.cardio.isEmpty {
                        FadioCard {
                            FadioSectionHeader("workout.load.cardio")
                            ForEach(Array(load.cardio.enumerated()), id: \.offset) { item in
                                HStack {
                                    FadioIconBadge(systemName: "figure.run", color: .fadioSky, size: 32)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(verbatim: item.element.name ?? String(localized: "workout.defaultName"))
                                            .font(.subheadline.weight(.semibold))
                                        if let day = item.element.day {
                                            Text(verbatim: WorkoutText.day(day))
                                                .font(.caption)
                                                .foregroundStyle(Color.fadioInk2)
                                        }
                                    }
                                    Spacer()
                                    Text(verbatim: WorkoutText.duration(item.element.durationSec ?? 0))
                                        .font(.subheadline.monospacedDigit())
                                }
                                .frame(minHeight: 44)
                                .accessibilityElement(children: .combine)
                            }
                        }
                    }
                } else if let error = model.loadSummary.error {
                    ErrorStateView(message: error.userMessage) { await model.load() }
                        .frame(minHeight: 320)
                } else {
                    LoadingStateView()
                        .frame(minHeight: 320)
                }
            }
            .padding()
        }
        .refreshable { await model.load() }
    }
}

enum LoadText {
    static func value(_ value: Double, metric: LoadMetric) -> String {
        switch metric {
        case .volume: return WorkoutText.volume(value)
        case .reps: return Format.whole(value)
        case .duration: return WorkoutText.duration(value)
        }
    }

    static func zone(_ zone: LoadZone?) -> LocalizedStringKey {
        switch zone {
        case .low: return "workout.load.zone.low"
        case .ideal: return "workout.load.zone.ideal"
        case .high: return "workout.load.zone.high"
        case nil: return "workout.load.zone.none"
        }
    }

    static func color(_ zone: LoadZone?) -> Color {
        switch zone {
        case .low: return .fadioSky
        case .ideal: return .fadioSuccess
        case .high: return .fadioCoral
        case nil: return .fadioTrack
        }
    }
}

/// Le rapport 7 j / 28 j, en demi-jauge, avec sa valeur écrite.
struct LoadRatioCard: View {
    let load: TrainingLoad
    let metric: LoadMetric

    var body: some View {
        FadioCard {
            FadioSectionHeader("workout.load.ratio")
            ViewThatFits(in: .horizontal) {
                HStack(spacing: FadioSpacing.m) { gauge.frame(width: 160); numbers }
                VStack(alignment: .leading, spacing: FadioSpacing.m) { gauge.frame(maxWidth: 220); numbers }
            }
            Text("workout.load.explain")
                .font(.caption)
                .foregroundStyle(Color.fadioInk2)
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
    }

    private var gauge: some View {
        ZStack(alignment: .bottom) {
            FadioSemiGauge(progress: min(1, (load.ratio ?? 0) / 2), color: LoadText.color(load.zone))
            Text(verbatim: load.ratio.map { $0.formatted(.number.precision(.fractionLength(2))) } ?? "—")
                .font(.title2.weight(.bold).monospacedDigit())
        }
    }

    private var numbers: some View {
        VStack(alignment: .leading, spacing: FadioSpacing.xs) {
            Text(LoadText.zone(load.zone))
                .font(.headline)
                .foregroundStyle(load.zone == .high ? Color.fadioCoralText : (load.zone == .ideal ? Color.fadioSuccessText : Color.fadioSkyText))
            Text("workout.load.acute \(LoadText.value(load.acute, metric: metric))")
                .font(.subheadline.monospacedDigit())
            Text("workout.load.chronic \(LoadText.value(load.chronic, metric: metric))")
                .font(.subheadline.monospacedDigit())
                .foregroundStyle(Color.fadioInk2)
        }
    }
}

/// Le volume des 8 dernières semaines, en barres, avec l'évolution écrite.
struct WeeklyVolumeCard: View {
    let series: [WeeklyVolume]
    let metric: LoadMetric

    var body: some View {
        FadioCard {
            FadioSectionHeader("workout.load.weekly") {
                if let trend = WeeklyVolume.trendPercent(series) {
                    Text(verbatim: (trend > 0 ? "+" : "") + "\(trend) %")
                        .font(.subheadline.weight(.bold).monospacedDigit())
                        .foregroundStyle(trend >= 0 ? Color.fadioSuccessText : Color.fadioCoralText)
                        .accessibilityLabel(Text("workout.load.trend \(trend)"))
                }
            }
            Chart {
                ForEach(series) { week in
                    BarMark(x: .value(String(localized: "workout.chart.date"), WorkoutText.chartDate(week.weekStart), unit: .weekOfYear),
                            y: .value(String(localized: "workout.load.metric"), week.value))
                        .foregroundStyle(week.id == series.last?.id ? Color.fadioViolet : Color.fadioViolet.opacity(0.45))
                        .cornerRadius(4)
                }
            }
            .chartYAxis(.hidden)
            .frame(height: 160)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text("workout.load.weekly"))
            .accessibilityValue(Text(verbatim: series.map { WorkoutText.shortDay($0.weekStart) + " " + LoadText.value($0.value, metric: metric) }.joined(separator: ", ")))
            if let last = series.last {
                Text("workout.load.thisWeek \(LoadText.value(last.value, metric: metric))")
                    .font(.subheadline.monospacedDigit())
            }
        }
    }
}

/// Les muscles travaillés sur 7 jours : séries de travail par muscle.
struct MuscleLoadCard: View {
    let load: TrainingLoad

    var body: some View {
        FadioCard {
            FadioSectionHeader("workout.load.muscles")
            if load.muscles.isEmpty {
                Text("workout.load.muscles.empty")
                    .foregroundStyle(Color.fadioInk2)
            }
            ForEach(load.muscles) { muscle in
                VStack(alignment: .leading, spacing: FadioSpacing.xxs) {
                    HStack {
                        Text(verbatim: WorkoutText.muscle(muscle.muscle))
                            .font(.subheadline.weight(.semibold))
                        Spacer()
                        Text("workout.load.sets \(Int(muscle.sets ?? 0))")
                            .font(.subheadline.monospacedDigit())
                            .foregroundStyle(Color.fadioInk2)
                    }
                    FadioProgressBar(progress: load.intensity(of: muscle.muscle), color: .fadioCoral)
                }
                .accessibilityElement(children: .combine)
            }
        }
    }
}

// MARK: Progression

/// La progression : frise des records et 1RM estimé des exercices travaillés.
struct ProgressionOverviewView: View {
    @Environment(\.fadioContext) private var context
    @Environment(AppModel.self) private var app
    @State private var model: TrainingHomeModel?
    @State private var curves: [String: [ProgressionPoint]] = [:]

    var body: some View {
        Group {
            if let model {
                content(model)
            } else {
                LoadingStateView()
            }
        }
        .background(Color.fadioBackground)
        .navigationTitle("workout.progression.title")
        .task(id: app.syncGeneration) {
            if model == nil { model = TrainingHomeModel(context: context) }
            await model?.load()
            await loadCurves()
        }
    }

    /// Les exercices suivis : ceux des records, au plus quatre.
    private var tracked: [PersonalRecord] { Array((model?.latestRecords ?? []).filter { $0.exerciseId != nil }.prefix(4)) }

    private func loadCurves() async {
        for record in tracked {
            guard let id = record.exerciseId, curves[id] == nil else { continue }
            if let fresh: Fresh<ExerciseProgression> = try? await context.reader.fetch(Endpoints.exerciseProgression(id, limit: 30)) {
                curves[id] = fresh.value.points.filter { $0.day != nil }.sorted { $0.day! < $1.day! }
            }
        }
    }

    @ViewBuilder
    private func content(_ model: TrainingHomeModel) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: FadioSpacing.m) {
                if model.records.isStale {
                    Label("workout.offlineData", systemImage: "wifi.slash")
                        .font(.footnote)
                        .foregroundStyle(Color.fadioInk2)
                }
                ForEach(tracked) { record in
                    if let id = record.exerciseId {
                        NavigationLink(value: WorkoutSheet.exercise(exerciseId: id, name: record.exerciseName)) {
                            FadioCard {
                                HStack {
                                    Text(verbatim: record.exerciseName ?? "—")
                                        .font(.headline)
                                    Spacer()
                                    Image(systemName: "chevron.right")
                                        .foregroundStyle(Color.fadioInk3)
                                        .accessibilityHidden(true)
                                }
                                if let points = curves[id], !points.isEmpty {
                                    ProgressChart(points: points)
                                        .frame(height: 140)
                                    if let best = points.compactMap(\.estimatedOneRepMaxKg).max() {
                                        Text("workout.progression.best \(Format.kg(best))")
                                            .font(.subheadline.monospacedDigit())
                                            .foregroundStyle(Color.fadioVioletText)
                                    }
                                } else {
                                    ProgressView().frame(maxWidth: .infinity, minHeight: 60)
                                }
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }
                FadioCard {
                    FadioSectionHeader("workout.progression.timeline")
                    if model.latestRecords.isEmpty {
                        Text("workout.summary.noRecords")
                            .foregroundStyle(Color.fadioInk2)
                    }
                    ForEach((model.records.value ?? []).sorted { ($0.achievedAt ?? "") > ($1.achievedAt ?? "") }.prefix(20)) { record in
                        WorkoutRecordRow(record: record)
                    }
                }
                NavigationLink(value: WorkoutSheet.exerciseCatalog) {
                    Label("workout.catalog.title", systemImage: "books.vertical")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.fadioSecondaryWide)
            }
            .padding()
        }
        .refreshable {
            await model.load()
            await loadCurves()
        }
    }
}

// MARK: Remplacer

/// Remplacer l'exercice en cours par un équivalent (mêmes muscles principaux).
struct ExerciseSwapView: View {
    let engine: LiveWorkoutModel
    let exercise: LiveExercise

    @Environment(\.dismiss) private var dismiss
    @State private var center = WorkoutCenter.shared
    @State private var showsCatalog = false

    var body: some View {
        NavigationStack {
            List {
                let alternatives = self.alternatives
                if alternatives.isEmpty {
                    Text("workout.swap.none")
                        .foregroundStyle(Color.fadioInk2)
                }
                ForEach(alternatives) { candidate in
                    Button {
                        Task {
                            await engine.replaceExercise(exercise.id, with: candidate)
                            Haptics.success()
                        }
                        dismiss()
                    } label: {
                        ExerciseRow(exercise: candidate)
                    }
                    .buttonStyle(.plain)
                }
                Button {
                    showsCatalog = true
                } label: {
                    Label("workout.swap.catalog", systemImage: "books.vertical")
                        .frame(minHeight: 44)
                }
            }
            .navigationTitle("workout.swap.title")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("action.cancel") { dismiss() } }
            }
            .task {
                if center.catalog?.all.isEmpty ?? false { await center.catalog?.refresh() }
            }
            .sheet(isPresented: $showsCatalog) {
                ExercisePickerView { picked in
                    Task { await engine.replaceExercise(exercise.id, with: picked) }
                    dismiss()
                }
            }
        }
    }

    private var alternatives: [Exercise] {
        let all = center.catalog?.all ?? []
        guard let source = center.catalog?.exercise(id: exercise.exerciseId) else { return [] }
        return ExerciseAlternatives.list(for: source, in: all)
    }
}
