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
    /// Dans l'onglet Entraînement (section Exercices) : le titre reste celui de l'onglet.
    var embedded = false
    /// Le sélecteur de l'onglet, en première ligne de la liste quand le catalogue y est intégré.
    var header: AnyView? = nil

    @State private var center = WorkoutCenter.shared
    @State private var showsCreate = false
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        if embedded {
            catalogBody
        } else {
            catalogBody
                .navigationTitle(isPicking ? LocalizedStringKey("workout.catalog.pickTitle") : LocalizedStringKey("workout.catalog.title"))
                .navigationBarTitleDisplayMode(.inline)
        }
    }

    private var catalogBody: some View {
        Group {
            if let catalog = center.catalog {
                if embedded { embeddedContent(catalog) } else { content(catalog) }
            } else {
                VStack(spacing: 0) {
                    header.padding(.horizontal)
                    LoadingStateView()
                }
            }
        }
    }

    private var isPicking: Bool {
        if case .pick = mode { return true }
        return false
    }

    /// Dans l'onglet Entraînement : la même page qui défile que Programme et Progression (sélecteur en premier),
    /// pour que le titre et le sélecteur ne bougent pas d'une section à l'autre. Une `List` avec `searchable`
    /// remplace le grand titre par le champ et décale tout.
    private func embeddedContent(_ catalog: ExerciseCatalogModel) -> some View {
        @Bindable var catalog = catalog
        let lists = catalog.lists
        return ScrollView {
            LazyVStack(alignment: .leading, spacing: 0, pinnedViews: [.sectionHeaders]) {
                header
                    .padding(.horizontal)
                Section {
                    if catalog.isStale {
                        Label("workout.catalog.offline", systemImage: "wifi.slash")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(Color.fadioInk2)
                            .padding(.horizontal)
                            .padding(.bottom, FadioSpacing.xs)
                    }
                    if lists.isEmpty {
                        emptyState(catalog)
                            .frame(maxWidth: .infinity, minHeight: 320)
                    } else {
                        ForEach(lists) { list in
                            if let title = Self.title(list, among: lists) {
                                ExerciseListTitle(title: title, catalog: list.kind == .mine ? catalog : nil)
                                    .padding(.horizontal)
                                    .padding(.top, list.id == lists.first?.id ? 0 : FadioSpacing.l)
                                    .padding(.bottom, FadioSpacing.xs)
                            }
                            ForEach(list.exercises) { exercise in
                                CatalogCardRow(exercise: exercise, isFirst: exercise.id == list.exercises.first?.id,
                                               isLast: exercise.id == list.exercises.last?.id) {
                                    Task { try? await catalog.archive(exercise) }
                                }
                                .padding(.horizontal)
                            }
                        }
                    }
                } header: {
                    // Recherche et types restent sous les yeux pendant que la liste défile.
                    VStack(spacing: FadioSpacing.xs) {
                        HStack(spacing: FadioSpacing.xs) {
                            CatalogSearchField(text: $catalog.searchText)
                            filterMenu(catalog)
                                .labelStyle(.iconOnly)
                                .font(.title3)
                                .frame(minWidth: 44, minHeight: 44)
                            Button {
                                showsCreate = true
                            } label: {
                                Label("workout.catalog.create", systemImage: "plus")
                                    .labelStyle(.iconOnly)
                                    .font(.title3)
                                    .frame(minWidth: 44, minHeight: 44)
                            }
                        }
                        .foregroundStyle(Color.fadioVioletText)
                        .padding(.horizontal)
                        CategoryChips(selection: $catalog.category)
                    }
                    .padding(.vertical, FadioSpacing.xs)
                    .background(Color.fadioBackground)
                }
            }
            .padding(.bottom, FadioSpacing.xxl)
        }
        .scrollDismissesKeyboard(.immediately)
        .refreshable { await reload(catalog) }
        .task { await catalog.refresh() }
        .task { await catalog.loadUsage() }
        .sheet(isPresented: $showsCreate) {
            CustomExerciseForm(catalog: catalog) { _ in }
        }
    }

    private func reload(_ catalog: ExerciseCatalogModel) async {
        await catalog.refresh()
        // Tout l'historique se relit derrière, sans retenir la page.
        Task { await catalog.loadUsage(force: true) }
    }

    /// Le titre d'une liste. Aucun pour des résultats de recherche, ni quand il n'y a que le catalogue.
    private static func title(_ list: ExerciseList, among lists: [ExerciseList]) -> LocalizedStringKey? {
        switch list.kind {
        case .mine: return "workout.catalog.list.mine"
        case .basics(let group):
            switch group {
            case .chest: return "workout.catalog.list.chest"
            case .back: return "workout.catalog.list.back"
            case .shoulders: return "workout.catalog.list.shoulders"
            case .legs: return "workout.catalog.list.legs"
            case .arms: return "workout.catalog.list.arms"
            case .core: return "workout.catalog.list.core"
            case .cardio: return "workout.catalog.list.cardio"
            }
        case .all: return lists.count > 1 ? "workout.catalog.list.all" : nil
        case .results: return nil
        }
    }

    @ViewBuilder
    private func emptyState(_ catalog: ExerciseCatalogModel) -> some View {
        if catalog.isLoading {
            LoadingStateView()
        } else if let error = catalog.error {
            ErrorStateView(message: error.userMessage) { await catalog.refresh() }
        } else if !catalog.searchText.isEmpty {
            FadioEmptyState(pose: .search, title: "today.search.empty \(catalog.searchText)", message: "workout.catalog.search.empty")
        } else {
            FadioEmptyState(pose: .lift, title: "workout.catalog.empty")
        }
    }

    @ViewBuilder
    private func content(_ catalog: ExerciseCatalogModel) -> some View {
        @Bindable var catalog = catalog
        // Les types sont posés au-dessus de la liste, pas dedans : ils ne défilent que de gauche à droite.
        VStack(spacing: 0) {
            CatalogSearchField(text: $catalog.searchText)
                .padding(.horizontal, FadioSpacing.m)
                .padding(.top, FadioSpacing.xs)
            CategoryChips(selection: $catalog.category)
                .padding(.vertical, FadioSpacing.xs)
            exerciseList(catalog)
        }
        .background(Color.fadioBackground.ignoresSafeArea())
        .task { await catalog.refresh() }
        .task { await catalog.loadUsage() }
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
                    catalog.markPicked(created)
                    onPick(created)
                    dismiss()
                }
            }
        }
    }

    private func exerciseList(_ catalog: ExerciseCatalogModel) -> some View {
        let lists = catalog.lists
        return List {
            if catalog.isStale {
                Label("workout.catalog.offline", systemImage: "wifi.slash")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Color.fadioInk2)
                    .listRowBackground(Color.clear)
            }
            ForEach(lists) { list in
                Section {
                    ForEach(list.exercises) { exercise in
                        row(exercise, in: catalog)
                            .listRowBackground(Color.fadioSurface)
                            .swipeActions {
                                if exercise.isCustom == true {
                                    Button("workout.catalog.archive", role: .destructive) {
                                        Task { try? await catalog.archive(exercise) }
                                    }
                                }
                            }
                    }
                } header: {
                    if let title = Self.title(list, among: lists) {
                        ExerciseListTitle(title: title, catalog: list.kind == .mine ? catalog : nil)
                            .textCase(nil)
                    }
                }
            }
        }
        .workoutListBackground()
        .overlay {
            if lists.isEmpty { emptyState(catalog) }
        }
        .contentMargins(.top, FadioSpacing.xs, for: .scrollContent)
        .scrollDismissesKeyboard(.immediately)
        .refreshable { await reload(catalog) }
    }

    @ViewBuilder
    private func row(_ exercise: Exercise, in catalog: ExerciseCatalogModel) -> some View {
        switch mode {
        case .browse:
            NavigationLink(value: WorkoutSheet.exercise(exerciseId: exercise.id, name: exercise.displayName)) {
                ExerciseRow(exercise: exercise)
            }
        case .pick(let onPick):
            Button {
                catalog.markPicked(exercise)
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

/// Le champ de recherche de la section Exercices, dans la page (toujours sous le sélecteur).
private struct CatalogSearchField: View {
    @Binding var text: String

    var body: some View {
        HStack(spacing: FadioSpacing.xs) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(Color.fadioInk3)
                .accessibilityHidden(true)
            TextField("workout.catalog.search", text: $text)
                .foregroundStyle(Color.fadioInk)
                .autocorrectionDisabled()
                .submitLabel(.search)
            if !text.isEmpty {
                Button {
                    text = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(Color.fadioInk3)
                        .frame(minWidth: 32, minHeight: 44)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text("workout.catalog.search.clear"))
            }
        }
        .padding(.horizontal, FadioSpacing.s)
        .frame(minHeight: 44)
        .background(Color.fadioSurface, in: Capsule())
    }
}

/// Le titre d'une liste d'exercices, le même dans l'onglet Sport et dans le choix d'un exercice.
private struct ExerciseListTitle: View {
    let title: LocalizedStringKey
    /// « Mes exercices » seulement : le choix de l'ordre, sous le titre.
    var catalog: ExerciseCatalogModel?

    var body: some View {
        VStack(alignment: .leading, spacing: FadioSpacing.xs) {
            Text(title)
                .font(.headline)
                .foregroundStyle(Color.fadioInk)
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityAddTraits(.isHeader)
            if let catalog {
                Picker("workout.catalog.sort", selection: sort(catalog)) {
                    Text("workout.catalog.sort.recent").tag(ExerciseHabitSort.recent)
                    Text("workout.catalog.sort.frequent").tag(ExerciseHabitSort.frequent)
                }
                .pickerStyle(.segmented)
                .sensoryFeedback(.selection, trigger: catalog.habitSort)
            }
        }
    }

    /// Le choix est gardé d'une ouverture à l'autre.
    private func sort(_ catalog: ExerciseCatalogModel) -> Binding<ExerciseHabitSort> {
        Binding(get: { catalog.habitSort }, set: { value in
            catalog.habitSort = value
            UserDefaults.standard.set(value.rawValue, forKey: WorkoutCenter.habitSortKey)
        })
    }
}

/// Une ligne de la carte arrondie : seules la première et la dernière portent les coins, pour que la liste
/// (plus de mille exercices) reste paresseuse.
private struct CatalogCardRow: View {
    let exercise: Exercise
    let isFirst: Bool
    let isLast: Bool
    let archive: () -> Void

    var body: some View {
        NavigationLink(value: WorkoutSheet.exercise(exerciseId: exercise.id, name: exercise.displayName)) {
            HStack(spacing: FadioSpacing.xs) {
                ExerciseRow(exercise: exercise)
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(Color.fadioInk3)
                    .accessibilityHidden(true)
            }
            .padding(.horizontal, FadioSpacing.m)
            .padding(.vertical, FadioSpacing.xxs)
            .background(Color.fadioSurface)
            .overlay(alignment: .bottom) {
                if !isLast {
                    Color.fadioLine
                        .frame(height: 1)
                        .padding(.leading, FadioSpacing.m + ExerciseRow.imageSize + FadioSpacing.s)
                }
            }
            .clipShape(UnevenRoundedRectangle(topLeadingRadius: isFirst ? FadioRadius.card : 0,
                                              bottomLeadingRadius: isLast ? FadioRadius.card : 0,
                                              bottomTrailingRadius: isLast ? FadioRadius.card : 0,
                                              topTrailingRadius: isFirst ? FadioRadius.card : 0, style: .continuous))
        }
        .buttonStyle(.plain)
        .contextMenu {
            if exercise.isCustom == true {
                Button("workout.catalog.archive", role: .destructive, action: archive)
            }
        }
    }
}

struct ExerciseRow: View {
    static let imageSize: CGFloat = 52

    let exercise: Exercise

    var body: some View {
        HStack(spacing: FadioSpacing.s) {
            if ExerciseMedia.hasMedia(exercise) {
                ExerciseThumb(exercise: exercise, cornerRadius: 14)
                    .frame(width: Self.imageSize, height: Self.imageSize)
            } else {
                FadioIconBadge(systemName: ExerciseCategoryStyle.symbol(exercise.category),
                               color: ExerciseCategoryStyle.color(exercise.category), size: Self.imageSize)
            }
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: FadioSpacing.xs) {
                    Text(verbatim: exercise.displayName ?? "—")
                        .font(.body.weight(.semibold))
                        .foregroundStyle(Color.fadioInk)
                        .multilineTextAlignment(.leading)
                    if exercise.isCustom == true {
                        Text("workout.catalog.customBadge")
                            .font(.caption2.weight(.bold))
                            .foregroundStyle(Color.fadioCoralText)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Color.fadioCoral.opacity(0.15), in: Capsule())
                    }
                }
                let details = [exercise.primaryMuscle.map(WorkoutText.muscle), exercise.equipment.map(WorkoutText.equipment)].compactMap { $0 }
                if !details.isEmpty {
                    Text(verbatim: details.joined(separator: " · "))
                        .font(.caption)
                        .foregroundStyle(Color.fadioInk2)
                }
            }
            Spacer(minLength: 0)
        }
        .frame(minHeight: 60, alignment: .leading)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

/// La pastille d'un exercice selon sa catégorie : corail pour la force (l'effort), bleu pour le cardio.
enum ExerciseCategoryStyle {
    static func symbol(_ raw: String?) -> String {
        guard let symbolCategory = ExerciseCategory(rawValue: raw ?? "") else { return "figure.strengthtraining.traditional" }
        switch symbolCategory {
        case .strength: return "dumbbell.fill"
        case .cardio: return "heart.fill"
        case .mobility: return "figure.flexibility"
        case .sport: return "sportscourt.fill"
        case .other: return "figure.strengthtraining.traditional"
        }
    }

    static func color(_ raw: String?) -> Color {
        guard let category = ExerciseCategory(rawValue: raw ?? "") else { return .fadioViolet }
        switch category {
        case .strength: return .fadioCoral
        case .cardio: return .fadioSky
        case .mobility, .sport, .other: return .fadioViolet
        }
    }
}

/// Filtre rapide par catégorie, au-dessus de la liste (le menu Filtres garde tous les critères).
private struct CategoryChips: View {
    @Binding var selection: ExerciseCategory?

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: FadioSpacing.xs) {
                chip(title: Text("workout.catalog.all"), isOn: selection == nil) { selection = nil }
                ForEach(ExerciseCategory.allCases, id: \.self) { category in
                    chip(title: Text(verbatim: WorkoutText.category(category)), isOn: selection == category) {
                        selection = selection == category ? nil : category
                    }
                }
            }
            .padding(.horizontal, FadioSpacing.m)
        }
        // Les pastilles ne glissent que de gauche à droite.
        .scrollBounceBehavior(.basedOnSize, axes: .vertical)
        .fixedSize(horizontal: false, vertical: true)
    }

    private func chip(title: Text, isOn: Bool, action: @escaping () -> Void) -> some View {
        Button {
            action()
            Haptics.selection()
        } label: {
            title
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(isOn ? Color.white : Color.fadioVioletText)
                .padding(.horizontal, FadioSpacing.m)
                .frame(minHeight: 44)
                .background(isOn ? Color.fadioViolet : Color.fadioViolet.opacity(0.12), in: Capsule())
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isOn ? [.isSelected] : [])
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
                Section {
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
                        Text(verbatim: error).foregroundStyle(Color.fadioCoralText)
                    }
                }
                .listRowBackground(Color.fadioSurface)
            }
            .workoutListBackground()
            .tint(Color.fadioViolet)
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
