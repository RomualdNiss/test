import SwiftUI
import UIKit
import FadioFeatures

/// La séance en plein écran : « Avant de commencer », la séance en direct, puis « Terminer la séance ».
struct LiveWorkoutScreen: View {
    let start: WorkoutStart

    @Environment(AppModel.self) private var app
    @Environment(AppRouter.self) private var router
    @Environment(\.fadioContext) private var context
    @State private var center = WorkoutCenter.shared
    @State private var preview: WorkoutPreviewModel?
    @State private var finish: FinishWorkoutModel?

    var body: some View {
        Group {
            // L'écran de fin passe avant tout : pendant l'enregistrement, la séance en cours n'existe déjà plus.
            if let finish, let engine = center.engine {
                FinishWorkoutView(model: finish, back: { self.finish = nil }, delete: { delete(engine) }) { name in
                    await save(finish, engine: engine, name: name)
                }
            } else if let preview, center.engine?.hasActiveSession != true {
                WorkoutPreviewView(model: preview, close: { router.endWorkout() }) { begin(preview) }
            } else if let engine = center.engine {
                LiveWorkoutContent(engine: engine, start: start) { finish = engine.state.map { FinishWorkoutModel(context: context, live: $0) } }
            } else {
                LoadingStateView()
            }
        }
        .background(Color.fadioBackground.ignoresSafeArea())
        .task { await open() }
        .onAppear { UIApplication.shared.isIdleTimerDisabled = true }
        .onDisappear { UIApplication.shared.isIdleTimerDisabled = false }
    }

    private func open() async {
        await center.configure(model: app)
        guard let engine = center.engine else { return }
        // Une séance prévue se regarde d'abord ; si elle ne se charge pas, on commence sans détour.
        if WorkoutPreviewModel.applies(to: start), !engine.hasActiveSession, engine.phase != .starting {
            let model = preview ?? WorkoutPreviewModel(context: context, start: start) { WorkoutCenter.shared.catalog?.exercise(id: $0) }
            preview = model
            await model.load()
            guard model.phase == .unavailable else { return }
            preview = nil
        }
        await engine.start(start)
        await center.loadCatalogIfNeeded()
    }

    private func begin(_ model: WorkoutPreviewModel) {
        guard let engine = center.engine else { return }
        engine.pendingPreparation = model.preparation
        preview = nil
        Haptics.tap()
        Task { await engine.start(start) }
    }

    /// L'écran de fin reste affiché jusqu'à la fermeture : la séance, elle, n'existe déjà plus.
    private func delete(_ engine: LiveWorkoutModel) {
        Task {
            await engine.abandon()
            router.endWorkout()
        }
    }

    private func save(_ model: FinishWorkoutModel, engine: LiveWorkoutModel, name: String) async {
        guard let id = await model.finish(with: engine, fallbackName: name) else { return }
        router.endWorkout()
        // Laisse le plein écran se fermer avant d'ouvrir le bilan.
        try? await Task.sleep(for: .milliseconds(500))
        router.present(.workout(.summary(sessionId: id)))
    }
}

private struct LiveWorkoutContent: View {
    let engine: LiveWorkoutModel
    let start: WorkoutStart
    let finish: () -> Void

    @Environment(AppRouter.self) private var router
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage("workoutBenchMode") private var bench = false
    @AppStorage("workoutLiveMode") private var mode = LiveMode.flow
    @State private var sheet: LiveSheet?
    @State private var showsBigRest = false
    @State private var isScrolled = false
    /// Le repos vient de finir tout seul : « Go » trois secondes.
    @State private var go: Date?
    @State private var confirmsEmptyEnd = false
    @State private var confirmsPendingLap = false

    var body: some View {
        // La barre de navigation est cachée ; la pile sert à la touche « OK » des claviers numériques.
        NavigationStack {
            Group {
                switch engine.phase {
                case .idle, .starting:
                    LoadingStateView()
                case .failed(let error):
                    ErrorStateView(message: error.userMessage) { await engine.start(start) }
                        .overlay(alignment: .topTrailing) {
                            Button("workout.close") { router.endWorkout() }
                                .buttonStyle(LiveLinkStyle())
                                .padding(.horizontal, FadioSpacing.l)
                        }
                case .active, .finished:
                    if let state = engine.state { active(state) } else { LoadingStateView() }
                }
            }
            .background(Color.fadioBackground.ignoresSafeArea())
            .toolbar(.hidden, for: .navigationBar)
            .keyboardDoneButton()
        }
        // Seulement quand une série est validée (pas quand on annule une validation).
        .sensoryFeedback(.success, trigger: engine.state?.completedSets ?? 0) { old, new in new > old }
    }

    @ViewBuilder
    private func active(_ state: LiveWorkoutState) -> some View {
        let rest = state.isPaused ? nil : state.rest
        VStack(spacing: 0) {
            LiveHeader(state: state, isCollapsed: isScrolled || (showsBigRest && rest != nil) || state.cardio != nil, mode: $mode,
                       minimize: { router.minimizeWorkout() }, end: end, showInfo: { sheet = .info }, showMuscles: { sheet = .muscles })
            if showsBigRest, let rest {
                RestBigView(engine: engine, rest: rest) { withAnimation(animation) { showsBigRest = false } }
            } else {
                content(state)
                    .safeAreaInset(edge: .bottom, spacing: 0) {
                        if state.isPaused {
                            pausedBar
                        } else {
                            RestDock(engine: engine, expand: { withAnimation(animation) { showsBigRest = true } }, go: $go)
                        }
                    }
            }
        }
        .animation(animation, value: isScrolled)
        .animation(animation, value: state.rest == nil)
        .animation(animation, value: go)
        .task(id: rest?.endsAt) { await follow(rest) }
        .onChange(of: rest == nil) { _, isOver in if isOver { showsBigRest = false } }
        .sheet(item: $sheet) { sheet in present(sheet) }
        .confirmationDialog("workout.end.empty.title", isPresented: $confirmsEmptyEnd, titleVisibility: .visible) {
            Button(engine.abandonKeepsPlannedSession ? LocalizedStringKey("workout.end.abandon.keepPlan")
                                                     : LocalizedStringKey("workout.end.abandon"), role: .destructive, action: abandon)
            Button("workout.end.continue", role: .cancel) {}
        } message: {
            Text("workout.end.empty.message")
        }
        .confirmationDialog("workout.end.lap.title", isPresented: $confirmsPendingLap, titleVisibility: .visible) {
            Button("workout.end.lap.save") {
                Task {
                    if let lap = pendingLap { await engine.complete(exerciseID: lap.exerciseID, setID: lap.setID) }
                    finish()
                }
            }
            Button("workout.end.lap.discard", role: .destructive) {
                if engine.state?.completedSets == 0 { confirmsEmptyEnd = true } else { finish() }
            }
            Button("action.cancel", role: .cancel) {}
        } message: {
            Text("workout.end.lap.message")
        }
    }

    private var animation: Animation? { reduceMotion ? nil : FadioMotion.smooth }

    private func content(_ state: LiveWorkoutState) -> some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: FadioSpacing.s) {
                    Color.clear.frame(height: 1).id("top")
                    if mode == .flow || bench {
                        LiveFlowView(engine: engine, state: state, bench: bench, present: { sheet = $0 }, end: end)
                    } else {
                        LiveTableView(engine: engine, state: state) { sheet = $0 }
                    }
                    // Au banc et pendant un cardio, rien de rouge à toucher par erreur.
                    if !bench, state.cardio == nil {
                        DeleteWorkoutButton(keepsPlan: engine.abandonKeepsPlannedSession, action: abandon)
                            .padding(.top, FadioSpacing.l)
                    }
                }
                .padding(.horizontal, FadioSpacing.m)
                .padding(.bottom, FadioSpacing.l)
                .animation(animation, value: state.position)
            }
            .scrollDismissesKeyboard(.interactively)
            .onScrollGeometryChange(for: CGFloat.self) { $0.contentOffset.y + $0.contentInsets.top } action: { _, offset in
                // Deux seuils : replié en descendant, rouvert seulement tout en haut, sans hésiter entre les deux.
                if offset > 70, !isScrolled { isScrolled = true } else if offset < 4, isScrolled { isScrolled = false }
            }
            .onChange(of: engine.current?.set.id) {
                // Dans le fil, la série à faire revient sous les yeux ; la feuille ne bouge pas.
                if mode == .flow || bench { withAnimation(animation) { proxy.scrollTo("top", anchor: .top) } }
            }
            .onChange(of: mode) {
                bench = false
                proxy.scrollTo("top", anchor: .top)
            }
        }
    }

    private var pausedBar: some View {
        HStack(spacing: FadioSpacing.s) {
            Label("workout.paused", systemImage: "pause.circle.fill")
                .font(.headline.weight(.heavy))
                .foregroundStyle(Color.fadioInk)
            Spacer(minLength: 0)
            Button("workout.resumeSession") { Task { await engine.togglePause() } }
                .buttonStyle(.fadioSecondary)
        }
        .padding(FadioSpacing.m)
        .background(Color.fadioSurface, in: RoundedRectangle(cornerRadius: 30, style: .continuous))
        .overlay { RoundedRectangle(cornerRadius: 30, style: .continuous).strokeBorder(Color.fadioLine, lineWidth: 1) }
        .padding(.horizontal, FadioSpacing.s)
        .padding(.bottom, FadioSpacing.xs)
    }

    @ViewBuilder
    private func present(_ sheet: LiveSheet) -> some View {
        switch sheet {
        case .picker:
            ExercisePickerView { exercise in Task { await engine.addExercise(exercise, afterCurrent: true) } }
        case .info:
            LiveInfoSheet(engine: engine, bench: $bench, abandon: abandon)
        case .muscles:
            if let state = engine.state { MusclesSheet(shares: MuscleFocus.shares(state), completedSets: state.completedSets) }
        case .tool(let tool, let exerciseID):
            if let exercise = engine.state?.exercises.first(where: { $0.id == exerciseID }) {
                LiveToolSheet(tool: tool, engine: engine, exercise: exercise)
            }
        }
    }

    /// Attend la fin du repos ; la vibration et le « Go » ne viennent que s'il finit tout seul, sous les yeux.
    private func follow(_ rest: RestTimer?) async {
        guard let rest else {
            guard go != nil else { return }
            try? await Task.sleep(for: .seconds(3))
            if !Task.isCancelled { go = nil }
            return
        }
        go = nil
        let left = rest.endsAt.timeIntervalSinceNow
        if left > 0 { try? await Task.sleep(for: .seconds(left)) }
        guard !Task.isCancelled else { return }
        if Date.now.timeIntervalSince(rest.endsAt) < 2 {
            go = .now
            Haptics.success()
        }
        engine.clearRestIfOver()
    }

    // MARK: Terminer

    /// Un tour de cardio rempli mais pas validé : on ne le perd pas sans demander.
    private var pendingLap: (exerciseID: String, setID: String)? {
        for exercise in engine.state?.exercises ?? [] where exercise.isCardio {
            if let lap = exercise.sets.first(where: { !$0.completed && ($0.durationSec ?? 0) > 0 }) { return (exercise.id, lap.id) }
        }
        return nil
    }

    private func end() {
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
        if engine.state?.cardio != nil { engine.stopCardio() }
        if pendingLap != nil {
            confirmsPendingLap = true
        } else if (engine.state?.completedSets ?? 0) == 0 {
            confirmsEmptyEnd = true
        } else {
            finish()
        }
    }

    private func abandon() {
        Task {
            await engine.abandon()
            router.endWorkout()
        }
    }
}
