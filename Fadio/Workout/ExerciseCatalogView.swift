import SwiftUI
import FadioFeatures

/// Le catalogue d'exercices : recherche, filtres, exercices perso. Consultation (vers la progression)
/// ou choix (pour une séance ou un programme).
struct ExerciseCatalogView: View {
    enum Mode {
        case browse
        case pick((Exercise) -> Void)
    }

    let mode: Mode

    @State private var center = WorkoutCenter.shared
    @State private var showsCreate = false
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        Group {
            if let catalog = center.catalog {
                content(catalog)
            } else {
                LoadingStateView()
            }
        }
        .navigationTitle(isPicking ? LocalizedStringKey("workout.catalog.pickTitle") : LocalizedStringKey("workout.catalog.title"))
        .navigationBarTitleDisplayMode(.inline)
    }

    private var isPicking: Bool {
        if case .pick = mode { return true }
        return false
    }

    @ViewBuilder
    private func content(_ catalog: ExerciseCatalogModel) -> some View {
        @Bindable var catalog = catalog
        let exercises = catalog.exercises
        List {
            if catalog.isStale {
                Label("workout.catalog.offline", systemImage: "wifi.slash")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            ForEach(exercises) { exercise in
                row(exercise)
                    .swipeActions {
                        if exercise.isCustom == true {
                            Button("workout.catalog.archive", role: .destructive) {
                                Task { try? await catalog.archive(exercise) }
                            }
                        }
                    }
            }
        }
        .overlay {
            if exercises.isEmpty {
                if catalog.isLoading {
                    LoadingStateView()
                } else if let error = catalog.error {
                    ErrorStateView(message: error.userMessage) { await catalog.refresh() }
                } else if !catalog.searchText.isEmpty {
                    ContentUnavailableView.search(text: catalog.searchText)
                } else {
                    ContentUnavailableView("workout.catalog.empty", systemImage: "dumbbell")
                }
            }
        }
        .searchable(text: $catalog.searchText, prompt: Text("workout.catalog.search"))
        .refreshable { await catalog.refresh() }
        .task { await catalog.refresh() }
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) { filterMenu(catalog) }
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    showsCreate = true
                } label: {
                    Label("workout.catalog.create", systemImage: "plus")
                }
            }
        }
        .sheet(isPresented: $showsCreate) {
            CustomExerciseForm(catalog: catalog) { created in
                if case .pick(let onPick) = mode {
                    onPick(created)
                    dismiss()
                }
            }
        }
    }

    @ViewBuilder
    private func row(_ exercise: Exercise) -> some View {
        switch mode {
        case .browse:
            NavigationLink(value: WorkoutSheet.exerciseProgress(exerciseId: exercise.id, name: exercise.displayName)) {
                ExerciseRow(exercise: exercise)
            }
        case .pick(let onPick):
            Button {
                onPick(exercise)
                dismiss()
            } label: {
                ExerciseRow(exercise: exercise)
            }
            .buttonStyle(.plain)
        }
    }

    private static func filterSymbol(active: Bool) -> String {
        active ? "line.3.horizontal.decrease.circle.fill" : "line.3.horizontal.decrease.circle"
    }

    private func filterMenu(_ catalog: ExerciseCatalogModel) -> some View {
        @Bindable var catalog = catalog
        let active = catalog.category != nil || catalog.muscle != nil || catalog.equipment != nil || catalog.onlyCustom
        return Menu {
            Toggle("workout.catalog.onlyCustom", isOn: $catalog.onlyCustom)
            Picker("workout.catalog.category", selection: $catalog.category) {
                Text("workout.catalog.all").tag(ExerciseCategory?.none)
                ForEach(ExerciseCategory.allCases, id: \.self) { category in
                    Text(verbatim: WorkoutText.category(category)).tag(ExerciseCategory?.some(category))
                }
            }
            Picker("workout.catalog.muscle", selection: $catalog.muscle) {
                Text("workout.catalog.all").tag(String?.none)
                ForEach(catalog.muscles, id: \.self) { muscle in
                    Text(verbatim: WorkoutText.muscle(muscle)).tag(String?.some(muscle))
                }
            }
            Picker("workout.catalog.equipment", selection: $catalog.equipment) {
                Text("workout.catalog.all").tag(String?.none)
                ForEach(catalog.equipments, id: \.self) { equipment in
                    Text(verbatim: WorkoutText.equipment(equipment)).tag(String?.some(equipment))
                }
            }
            if active {
                Button("workout.catalog.clearFilters") {
                    catalog.category = nil
                    catalog.muscle = nil
                    catalog.equipment = nil
                    catalog.onlyCustom = false
                }
            }
        } label: {
            Label("workout.catalog.filters", systemImage: Self.filterSymbol(active: active))
        }
    }
}

struct ExerciseRow: View {
    let exercise: Exercise

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text(verbatim: exercise.displayName ?? "—")
                    .font(.body.weight(.medium))
                if exercise.isCustom == true {
                    Text("workout.catalog.customBadge")
                        .font(.caption2.weight(.semibold))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Color("Coral").opacity(0.15), in: Capsule())
                }
            }
            let details = [exercise.primaryMuscle.map(WorkoutText.muscle), exercise.equipment.map(WorkoutText.equipment)].compactMap { $0 }
            if !details.isEmpty {
                Text(verbatim: details.joined(separator: " · "))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .frame(minHeight: 44, alignment: .leading)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

/// Choisir un exercice (feuille autonome).
struct ExercisePickerView: View {
    let onPick: (Exercise) -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ExerciseCatalogView(mode: .pick(onPick))
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("action.cancel") { dismiss() } }
                }
        }
    }
}

/// Créer un exercice perso (utilisable tout de suite, même hors ligne).
private struct CustomExerciseForm: View {
    let catalog: ExerciseCatalogModel
    let created: (Exercise) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var category: ExerciseCategory = .strength
    @State private var muscle = ""
    @State private var equipment = ""
    @State private var error: String?

    var body: some View {
        NavigationStack {
            Form {
                TextField("workout.custom.name", text: $name)
                Picker("workout.catalog.category", selection: $category) {
                    ForEach(ExerciseCategory.allCases, id: \.self) { category in
                        Text(verbatim: WorkoutText.category(category)).tag(category)
                    }
                }
                Picker("workout.catalog.muscle", selection: $muscle) {
                    Text("workout.custom.none").tag("")
                    ForEach(catalog.muscles, id: \.self) { muscle in
                        Text(verbatim: WorkoutText.muscle(muscle)).tag(muscle)
                    }
                }
                Picker("workout.catalog.equipment", selection: $equipment) {
                    Text("workout.custom.none").tag("")
                    ForEach(catalog.equipments, id: \.self) { equipment in
                        Text(verbatim: WorkoutText.equipment(equipment)).tag(equipment)
                    }
                }
                if let error {
                    Text(verbatim: error).foregroundStyle(Color("Coral"))
                }
            }
            .navigationTitle("workout.custom.title")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("action.cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("workout.custom.save") {
                        Task {
                            do {
                                let exercise = try await catalog.createCustom(name: name, category: category,
                                                                             primaryMuscle: muscle.isEmpty ? nil : muscle,
                                                                             equipment: equipment.isEmpty ? nil : equipment)
                                dismiss()
                                created(exercise)
                            } catch {
                                self.error = error.userMessage
                            }
                        }
                    }
                    .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
        }
    }
}
