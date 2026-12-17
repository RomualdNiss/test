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
                Label("workout.offlineData", systemImage: "wifi.slash")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            ForEach(model.visible) { routine in
                NavigationLink(value: WorkoutSheet.routine(id: routine.id)) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(verbatim: routine.name ?? String(localized: "workout.programs.untitled"))
                            .font(.body.weight(.semibold))
                        Text("workout.programs.days \(routine.days?.count ?? 0)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .frame(minHeight: 44, alignment: .leading)
                }
                .swipeActions {
                    Button("workout.programs.delete", role: .destructive) {
                        Task { try? await model.delete(routine) }
                    }
                }
            }
            Section {
                NavigationLink(value: WorkoutSheet.schedule(routineId: nil)) {
                    Label("workout.schedule.title", systemImage: "calendar.badge.plus")
                }
                NavigationLink(value: WorkoutSheet.exerciseCatalog) {
                    Label("workout.catalog.title", systemImage: "books.vertical")
                }
                NavigationLink(value: WorkoutSheet.history) {
                    Label("workout.history.title", systemImage: "clock.arrow.circlepath")
                }
            }
        }
        .overlay {
            if model.visible.isEmpty {
                switch model.routines {
                case .idle, .loading:
                    LoadingStateView()
                case .failed(let failure, _):
                    ErrorStateView(message: failure.userMessage) { await model.load() }
                case .loaded:
                    ContentUnavailableView {
                        Label("workout.programs.empty.title", systemImage: "list.bullet.rectangle")
                    } description: {
                        Text("workout.programs.empty.message")
                    } actions: {
                        Button("workout.programs.create") { showsCreate = true }
                            .buttonStyle(.borderedProminent)
                    }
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
                    ForEach(day.sortedExercises) { item in
                        Button {
                            editing = EditedTarget(dayId: day.id, item: item)
                        } label: {
                            HStack {
                                Text(verbatim: item.displayName ?? "—")
                                    .foregroundStyle(.primary)
                                Spacer()
                                if let target = WorkoutText.target(item.target) {
                                    Text(verbatim: target)
                                        .font(.callout.monospacedDigit())
                                        .foregroundStyle(.secondary)
                                }
                            }
                            .frame(minHeight: 44)
                        }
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
                            .frame(minHeight: 44)
                    }
                    Button {
                        router.startWorkout(.routineDay(routineId: routineId, dayId: day.id,
                                                        name: day.name ?? model.routine.value?.name ?? String(localized: "workout.defaultName")))
                    } label: {
                        Label("workout.routine.startDay", systemImage: "play.fill")
                            .font(.body.weight(.semibold))
                            .frame(minHeight: 44)
                    }
                    .disabled((day.exercises ?? []).isEmpty)
                } header: {
                    HStack {
                        Text(verbatim: day.name?.isEmpty == false ? day.name! : String(localized: "workout.routine.dayNumber \((day.dayIndex ?? 0) + 1)"))
                        Spacer()
                        Menu {
                            Button(role: .destructive) {
                                Task { await run { try await model.deleteDay(day.id) } }
                            } label: {
                                Label("workout.routine.deleteDay", systemImage: "trash")
                            }
                        } label: {
                            Image(systemName: "ellipsis.circle")
                                .frame(width: 44, height: 44)
                        }
                        .accessibilityLabel(Text("workout.routine.dayActions"))
                    }
                }
            }
            Section {
                Button {
                    showsAddDay = true
                } label: {
                    Label("workout.routine.addDay", systemImage: "plus.rectangle.on.rectangle")
                        .frame(minHeight: 44)
                }
                NavigationLink(value: WorkoutSheet.schedule(routineId: routineId)) {
                    Label("workout.schedule.title", systemImage: "calendar.badge.plus")
                }
            }
        }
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
                        Button("workout.routine.addDay") { showsAddDay = true }
                            .buttonStyle(.borderedProminent)
                    }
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

    private func run(_ action: () async throws -> Void) async {
        do { try await action() } catch { self.error = error.userMessage }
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
                        LabeledContent("workout.target.setsLabel") { Text(sets, format: .number) }
                    }
                    Stepper(value: $low, in: 1...100) {
                        LabeledContent("workout.target.repMin") { Text(low, format: .number) }
                    }
                    Stepper(value: $high, in: 1...100) {
                        LabeledContent("workout.target.repMax") { Text(high, format: .number) }
                    }
                    Stepper(value: $rest, in: 0...600, step: 15) {
                        LabeledContent("workout.exercise.rest") { Text(verbatim: WorkoutText.clock(rest)) }
                    }
                } header: {
                    Text(verbatim: item.displayName ?? "")
                } footer: {
                    if let preview = WorkoutText.target(SetTarget(sets: sets, repRangeMin: low, repRangeMax: max(low, high))) {
                        Text(verbatim: preview)
                    }
                }
            }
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

    var body: some View {
        Group {
            if let model, let programs {
                form(model, programs)
            } else {
                LoadingStateView()
            }
        }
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
            Section("workout.schedule.weekdays") {
                ForEach(weekdays, id: \.number) { day in
                    Toggle(isOn: Binding(get: { model.weekdays.contains(day.number) }, set: { _ in model.toggle(day.number) })) {
                        Text(verbatim: day.name)
                    }
                }
            }
            Section {
                Stepper(value: $model.weeks, in: 1...26) {
                    LabeledContent("workout.schedule.weeks") { Text(model.weeks, format: .number) }
                }
            } footer: {
                Text("workout.schedule.summary \(model.sessionCount)")
            }
            if let error {
                Text(verbatim: error).foregroundStyle(Color("Coral"))
            }
        }
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("workout.schedule.save") {
                    Task {
                        do {
                            let name = programs.visible.first { $0.id == model.routineId }?.name
                            try await model.save(label: name)
                            dismiss()
                        } catch {
                            self.error = error.userMessage
                        }
                    }
                }
                .disabled(!model.canSave)
            }
        }
    }

    /// Lundi (1) … dimanche (7), noms dans la langue de l'iPhone.
    private var weekdays: [(number: Int, name: String)] {
        let symbols = Calendar.current.standaloneWeekdaySymbols // dimanche en premier
        return (1...7).map { number in (number, symbols[number % 7].capitalized) }
    }

    private func startBinding(_ model: ScheduleModel) -> Binding<Date> {
        Binding(
            get: { context.startOfDay(model.startDate) },
            set: { model.startDate = context.day(for: $0) })
    }
}
