import SwiftUI
import FadioFeatures

/// Mes programmes.
struct ProgramsView: View {
    @Environment(\.fadioContext) private var context
    @Environment(AppModel.self) private var app
    @State private var model: ProgramsModel?
    @State private var showsCreate = false
    @State private var newName = ""
    @State private var error: String?

    var body: some View {
        Group {
            if let model {
                list(model)
            } else {
                LoadingStateView()
            }
        }
        .background(Color.fadioBackground)
        .navigationTitle("workout.programs.title")
        .task(id: app.syncGeneration) {
            if model == nil { model = ProgramsModel(context: context) }
            await model?.load()
        }
    }

    @ViewBuilder
    private func list(_ model: ProgramsModel) -> some View {
        List {
            if model.routines.isStale {
                WorkoutStaleNotice()
            }
            if !model.visible.isEmpty {
                Section {
                    ForEach(model.visible) { routine in
                        NavigationLink(value: WorkoutSheet.routine(id: routine.id)) {
                            ProgramRow(routine: routine)
                        }
                        .listRowBackground(Color.fadioSurface)
                        .swipeActions {
                            Button("workout.programs.delete", role: .destructive) {
                                Task { try? await model.delete(routine) }
                            }
                        }
                    }
                }
            }
            Section {
                NavigationLink(value: WorkoutSheet.schedule(routineId: nil)) {
                    WorkoutLinkLabel(title: "workout.schedule.title", symbol: "calendar.badge.plus", color: .fadioViolet)
                }
                NavigationLink(value: WorkoutSheet.exerciseCatalog) {
                    WorkoutLinkLabel(title: "workout.catalog.title", symbol: "books.vertical", color: .fadioCoral)
                }
                NavigationLink(value: WorkoutSheet.history) {
                    WorkoutLinkLabel(title: "workout.history.title", symbol: "clock.arrow.circlepath", color: .fadioSky)
                }
            }
            .listRowBackground(Color.fadioSurface)
        }
        .workoutListBackground()
        .overlay {
            if model.visible.isEmpty {
                switch model.routines {
                case .idle, .loading:
                    LoadingStateView()
                case .failed(let failure, _):
                    ErrorStateView(message: failure.userMessage) { await model.load() }
                case .loaded:
                    ContentUnavailableView {
                        VStack(spacing: FadioSpacing.s) {
                            MascotView(pose: .tip, size: 96)
                            Text("workout.programs.empty.title")
                        }
                    } description: {
                        Text("workout.programs.empty.message")
                    } actions: {
                        Button {
                            showsCreate = true
                        } label: {
                            Label("workout.programs.create", systemImage: "plus")
                        }
                        .buttonStyle(.fadioPrimary)
                        .frame(maxWidth: 320)
                    }
                    .background(Color.fadioBackground)
                }
            }
        }
        .refreshable { await model.load() }
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    showsCreate = true
                } label: {
                    Label("workout.programs.create", systemImage: "plus")
                }
            }
        }
        .alert("workout.programs.create", isPresented: $showsCreate) {
            TextField("workout.programs.name", text: $newName)
            Button("action.cancel", role: .cancel) { newName = "" }
            Button("workout.programs.createAction") {
                let name = newName
                newName = ""
                Task {
                    do { try await model.create(name: name) } catch { self.error = error.userMessage }
                }
            }
        }
        .alert("state.error.title", isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) {
            Button("action.ok") { error = nil }
        } message: {
            Text(verbatim: error ?? "")
        }
    }
}

/// Un programme dans la liste : pastille, nom, jours et exercices.
private struct ProgramRow: View {
    let routine: Routine

    var body: some View {
        let days = routine.days ?? []
        let exerciseCount = days.reduce(0) { $0 + ($1.exercises?.count ?? 0) }
        HStack(spacing: FadioSpacing.s) {
            FadioIconBadge(systemName: "list.bullet.rectangle", color: .fadioViolet, size: 40)
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: routine.name ?? String(localized: "workout.programs.untitled"))
                    .font(.body.weight(.semibold))
                    .foregroundStyle(Color.fadioInk)
                HStack(spacing: FadioSpacing.xs) {
                    Text("workout.programs.days \(days.count)")
                    if exerciseCount > 0 {
                        Text(verbatim: "·")
                            .accessibilityHidden(true)
                        Text("workout.training.exercises \(exerciseCount)")
                    }
                }
                .font(.caption.monospacedDigit())
                .foregroundStyle(Color.fadioInk2)
            }
        }
        .frame(minHeight: 52, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

/// Un programme : ses jours, leurs exercices et cibles ; démarrer un jour.
struct RoutineView: View {
    let routineId: String

    @Environment(\.fadioContext) private var context
    @Environment(AppRouter.self) private var router
    @State private var model: RoutineEditorModel?
    @State private var pickingFor: String?
    @State private var editing: EditedTarget?
    @State private var showsAddDay = false
    @State private var showsRename = false
    @State private var text = ""
    @State private var error: String?

    struct EditedTarget: Identifiable {
        let dayId: String
        let item: RoutineExercise
        var id: String { item.id }
    }

    var body: some View {
        Group {
            if let model {
                content(model)
            } else {
                LoadingStateView()
            }
        }
        .background(Color.fadioBackground)
        .task {
            if model == nil { model = RoutineEditorModel(context: context, routineId: routineId, resolver: WorkoutCenter.shared.resolver) }
            await model?.load()
        }
    }

    @ViewBuilder
    private func content(_ model: RoutineEditorModel) -> some View {
        List {
            ForEach(model.days) { day in
                Section {
                    ForEach(Array(day.sortedExercises.enumerated()), id: \.element.id) { entry in
                        let item = entry.element
                        Button {
                            editing = EditedTarget(dayId: day.id, item: item)
                        } label: {
                            RoutineExerciseRow(number: entry.offset + 1, item: item)
                        }
                        .buttonStyle(.plain)
                        .listRowBackground(Color.fadioSurface)
                        .swipeActions {
                            Button("workout.routine.removeExercise", role: .destructive) {
                                Task { await run { try await model.removeExercise(item, from: day.id) } }
                            }
                        }
                    }
                    Button {
                        pickingFor = day.id
                    } label: {
                        Label("workout.addExercise", systemImage: "plus")
                            .font(.body.weight(.semibold))
                            .foregroundStyle(Color.fadioVioletText)
                            .frame(minHeight: 44)
                    }
                    .listRowBackground(Color.fadioSurface)
                    Button {
                        router.startWorkout(.routineDay(routineId: routineId, dayId: day.id,
                                                        name: day.name ?? model.routine.value?.name ?? String(localized: "workout.defaultName")))
                    } label: {
                        Label("workout.routine.startDay", systemImage: "play.fill")
                    }
                    .buttonStyle(.fadioPrimary)
                    .disabled((day.exercises ?? []).isEmpty)
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets(top: FadioSpacing.xs, leading: 0, bottom: FadioSpacing.xs, trailing: 0))
                } header: {
                    dayHeader(day, model: model)
                }
            }
            Section {
                Button {
                    showsAddDay = true
                } label: {
                    WorkoutLinkLabel(title: "workout.routine.addDay", symbol: "plus.rectangle.on.rectangle", color: .fadioViolet)
                }
                .buttonStyle(.plain)
                NavigationLink(value: WorkoutSheet.schedule(routineId: routineId)) {
                    WorkoutLinkLabel(title: "workout.schedule.title", symbol: "calendar.badge.plus", color: .fadioSky)
                }
            }
            .listRowBackground(Color.fadioSurface)
        }
        .workoutListBackground()
        .overlay {
            if model.days.isEmpty {
                switch model.routine {
                case .idle, .loading:
                    LoadingStateView()
                case .failed(let failure, nil):
                    ErrorStateView(message: failure.userMessage) { await model.load() }
                default:
                    ContentUnavailableView {
                        Label("workout.routine.empty", systemImage: "calendar")
                    } actions: {
                        Button {
                            showsAddDay = true
                        } label: {
                            Label("workout.routine.addDay", systemImage: "plus")
                        }
                        .buttonStyle(.fadioPrimary)
                        .frame(maxWidth: 320)
                    }
                    .background(Color.fadioBackground)
                }
            }
        }
        .navigationTitle(Text(verbatim: model.routine.value?.name ?? String(localized: "workout.programs.untitled")))
        .refreshable { await model.load() }
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("workout.routine.rename") {
                    text = model.routine.value?.name ?? ""
                    showsRename = true
                }
            }
        }
        .alert("workout.routine.addDay", isPresented: $showsAddDay) {
            TextField("workout.routine.dayName", text: $text)
            Button("action.cancel", role: .cancel) { text = "" }
            Button("action.done") {
                let name = text
                text = ""
                Task { await run { try await model.addDay(name: name) } }
            }
        }
        .alert("workout.routine.rename", isPresented: $showsRename) {
            TextField("workout.programs.name", text: $text)
            Button("action.cancel", role: .cancel) { text = "" }
            Button("action.done") {
                let name = text
                text = ""
                Task { await run { try await model.rename(name) } }
            }
        }
        .alert("state.error.title", isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) {
            Button("action.ok") { error = nil }
        } message: {
            Text(verbatim: error ?? "")
        }
        .sheet(isPresented: Binding(get: { pickingFor != nil }, set: { if !$0 { pickingFor = nil } })) {
            let dayId = pickingFor ?? ""
            ExercisePickerView { exercise in
                Task { await run { try await model.addExercise(exercise, to: dayId) } }
            }
        }
        .sheet(item: $editing) { edited in
            TargetEditor(item: edited.item) { sets, low, high, rest in
                Task { await run { try await model.updateTarget(edited.item, in: edited.dayId, sets: sets, repMin: low, repMax: high, restSec: rest) } }
            }
            .presentationDetents([.medium, .large])
        }
    }

    /// L'en-tête d'un jour : nom, exercices et durée estimée, menu d'actions.
    private func dayHeader(_ day: RoutineDay, model: RoutineEditorModel) -> some View {
        let count = day.exercises?.count ?? 0
        return HStack(alignment: .center, spacing: FadioSpacing.s) {
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: day.name?.isEmpty == false ? day.name! : String(localized: "workout.routine.dayNumber \((day.dayIndex ?? 0) + 1)"))
                    .font(.headline)
                    .foregroundStyle(Color.fadioInk)
                if count > 0 {
                    HStack(spacing: FadioSpacing.xs) {
                        Text("workout.training.exercises \(count)")
                        Text(verbatim: "·")
                            .accessibilityHidden(true)
                        Text("workout.express.estimate \(RoutineEstimate.minutes(day))")
                    }
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(Color.fadioInk2)
                }
            }
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)
            Spacer()
            Menu {
                Button(role: .destructive) {
                    Task { await run { try await model.deleteDay(day.id) } }
                } label: {
                    Label("workout.routine.deleteDay", systemImage: "trash")
                }
            } label: {
                Image(systemName: "ellipsis.circle")
                    .font(.title3)
                    .foregroundStyle(Color.fadioVioletText)
                    .frame(width: 44, height: 44)
            }
            .accessibilityLabel(Text("workout.routine.dayActions"))
        }
        .textCase(nil)
    }

    private func run(_ action: () async throws -> Void) async {
        do { try await action() } catch { self.error = error.userMessage }
    }
}

/// Un exercice d'un jour de programme : rang, nom, cible.
private struct RoutineExerciseRow: View {
    let number: Int
    let item: RoutineExercise

    var body: some View {
        HStack(spacing: FadioSpacing.s) {
            Text(verbatim: String(number))
                .font(.subheadline.weight(.bold).monospacedDigit())
                .foregroundStyle(Color.fadioCoralText)
                .frame(width: 32, height: 32)
                .background(Color.fadioCoral.opacity(0.15), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: item.displayName ?? "—")
                    .font(.body.weight(.medium))
                    .foregroundStyle(Color.fadioInk)
                    .multilineTextAlignment(.leading)
                if let target = WorkoutText.target(item.target) {
                    Text(verbatim: target)
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(Color.fadioInk2)
                }
            }
            Spacer(minLength: FadioSpacing.xs)
            Image(systemName: "slider.horizontal.3")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Color.fadioInk3)
                .accessibilityHidden(true)
        }
        .frame(minHeight: 48)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

/// Régler la cible d'un exercice de programme.
private struct TargetEditor: View {
    let item: RoutineExercise
    let save: (Int?, Int?, Int?, Double?) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var sets = 3
    @State private var low = 8
    @State private var high = 12
    @State private var rest: Double = 90

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Stepper(value: $sets, in: 1...12) {
                        LabeledContent("workout.target.setsLabel") { Text(sets, format: .number).monospacedDigit() }
                    }
                    Stepper(value: $low, in: 1...100) {
                        LabeledContent("workout.target.repMin") { Text(low, format: .number).monospacedDigit() }
                    }
                    Stepper(value: $high, in: 1...100) {
                        LabeledContent("workout.target.repMax") { Text(high, format: .number).monospacedDigit() }
                    }
                    Stepper(value: $rest, in: 0...600, step: 15) {
                        LabeledContent("workout.exercise.rest") { Text(verbatim: WorkoutText.clock(rest)).monospacedDigit() }
                    }
                } header: {
                    Text(verbatim: item.displayName ?? "")
                } footer: {
                    if let preview = WorkoutText.target(SetTarget(sets: sets, repRangeMin: low, repRangeMax: max(low, high))) {
                        Text(verbatim: preview)
                            .monospacedDigit()
                    }
                }
                .listRowBackground(Color.fadioSurface)
            }
            .workoutListBackground()
            .tint(Color.fadioViolet)
            .navigationTitle("workout.target.title")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("action.cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("action.done") {
                        save(sets, min(low, high), max(low, high), rest)
                        dismiss()
                    }
                }
            }
            .onAppear {
                sets = item.targetSets ?? 3
                low = item.repRangeMin ?? item.repRangeMax ?? 8
                high = item.repRangeMax ?? item.repRangeMin ?? 12
                rest = item.restSecDefault ?? WorkoutCenter.shared.engine?.defaultRestSec ?? LiveWorkoutAssumptions.defaultRestSec
            }
        }
    }
}

/// Planifier un programme sur des semaines (crée les séances prévues).
struct ScheduleView: View {
    let routineId: String?

    @Environment(\.fadioContext) private var context
    @Environment(\.dismiss) private var dismiss
    @State private var model: ScheduleModel?
    @State private var programs: ProgramsModel?
    @State private var error: String?
    @State private var isSaving = false

    var body: some View {
        Group {
            if let model, let programs {
                form(model, programs)
            } else {
                LoadingStateView()
            }
        }
        .background(Color.fadioBackground)
        .navigationTitle("workout.schedule.title")
        .task {
            if model == nil {
                model = ScheduleModel(context: context, routineId: routineId)
                programs = ProgramsModel(context: context)
            }
            await programs?.load()
        }
    }

    @ViewBuilder
    private func form(_ model: ScheduleModel, _ programs: ProgramsModel) -> some View {
        @Bindable var model = model
        Form {
            Section {
                Picker("workout.schedule.program", selection: $model.routineId) {
                    Text("workout.schedule.choose").tag(String?.none)
                    ForEach(programs.visible) { routine in
                        Text(verbatim: routine.name ?? String(localized: "workout.programs.untitled")).tag(String?.some(routine.id))
                    }
                }
                DatePicker("workout.schedule.start", selection: startBinding(model), displayedComponents: .date)
            }
            .listRowBackground(Color.fadioSurface)
            Section {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 44), spacing: FadioSpacing.xs)], spacing: FadioSpacing.xs) {
                    ForEach(weekdays, id: \.number) { day in
                        WeekdayChip(initial: day.initial, name: day.name, isOn: model.weekdays.contains(day.number)) {
                            model.toggle(day.number)
                            Haptics.selection()
                        }
                    }
                }
                .padding(.vertical, FadioSpacing.xxs)
            } header: {
                Text("workout.schedule.weekdays")
            }
            .listRowBackground(Color.fadioSurface)
            Section {
                Stepper(value: $model.weeks, in: 1...26) {
                    LabeledContent("workout.schedule.weeks") { Text(model.weeks, format: .number).monospacedDigit() }
                }
            }
            .listRowBackground(Color.fadioSurface)
            Section {
                VStack(alignment: .leading, spacing: FadioSpacing.s) {
                    Label {
                        Text("workout.schedule.summary \(model.sessionCount)")
                            .monospacedDigit()
                    } icon: {
                        Image(systemName: "calendar.badge.checkmark")
                            .foregroundStyle(Color.fadioVioletText)
                    }
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Color.fadioInk)
                    if let error {
                        Text(verbatim: error)
                            .font(.subheadline)
                            .foregroundStyle(Color.fadioCoralText)
                    }
                    Button {
                        Task { await save(model, programs) }
                    } label: {
                        Text("workout.schedule.save")
                    }
                    .buttonStyle(.fadioPrimary)
                    .disabled(!model.canSave || isSaving)
                }
                .padding(.vertical, FadioSpacing.xs)
            }
            .listRowBackground(Color.fadioSurface)
        }
        .workoutListBackground()
        .tint(Color.fadioViolet)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("workout.schedule.save") {
                    Task { await save(model, programs) }
                }
                .disabled(!model.canSave || isSaving)
            }
        }
    }

    private func save(_ model: ScheduleModel, _ programs: ProgramsModel) async {
        guard !isSaving else { return }
        isSaving = true
        defer { isSaving = false }
        do {
            let name = programs.visible.first { $0.id == model.routineId }?.name
            try await model.save(label: name)
            Haptics.success()
            dismiss()
        } catch {
            self.error = error.userMessage
        }
    }

    /// Lundi (1) … dimanche (7), noms dans la langue de l'iPhone.
    private var weekdays: [(number: Int, name: String, initial: String)] {
        let calendar = Calendar.current
        let symbols = calendar.standaloneWeekdaySymbols // dimanche en premier
        let initials = calendar.veryShortStandaloneWeekdaySymbols
        return (1...7).map { number in (number, symbols[number % 7].capitalized, initials[number % 7]) }
    }

    private func startBinding(_ model: ScheduleModel) -> Binding<Date> {
        Binding(
            get: { context.startOfDay(model.startDate) },
            set: { model.startDate = context.day(for: $0) })
    }
}

/// Un jour de la semaine à cocher : pastille ronde, violette quand le jour est choisi.
private struct WeekdayChip: View {
    let initial: String
    let name: String
    let isOn: Bool
    let toggle: () -> Void

    @ScaledMetric(relativeTo: .body) private var size: CGFloat = 44

    var body: some View {
        Button(action: toggle) {
            Text(verbatim: initial)
                .font(.headline)
                .foregroundStyle(isOn ? Color.white : Color.fadioInk)
                .frame(width: size, height: size)
                .background(isOn ? Color.fadioViolet : Color.fadioSurface2, in: Circle())
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .frame(maxWidth: .infinity)
        .accessibilityLabel(Text(verbatim: name))
        .accessibilityAddTraits(isOn ? [.isSelected] : [])
    }
}
