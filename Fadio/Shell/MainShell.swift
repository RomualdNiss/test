import SwiftUI
import FadioFeatures

/// L'app une fois connecté : trois onglets, la barre Fadio en bas, les feuilles et plein écrans pilotés par le routeur.
/// Chaque domaine fournit ses vues d'entrée (voir docs/ARCHITECTURE.md, « Coquille et points d'entrée »).
struct MainShell: View {
    @Environment(AppModel.self) private var model

    /// Ce qui est réellement à l'écran. SwiftUI ne présente pas pendant qu'une autre présentation se ferme :
    /// le routeur dit ce qu'on veut voir, la coquille retire d'abord ce qui est montré, puis présente la suite.
    @State private var shownSheet: SheetRoute?
    @State private var shownFullScreen: FullScreenRoute?
    @State private var shownWorkout: WorkoutStart?
    @State private var isDismissing = false
    @State private var dismissalID = 0

    private var router: AppRouter { model.router }

    var body: some View {
        @Bindable var router = model.router
        TabView(selection: $router.tab) {
            tab(.today) { TodayScreen() }
                .tabItem { Label("tab.today", systemImage: "sun.max") }
            tab(.week) { WeekScreen() }
                .tabItem { Label("tab.week", systemImage: "calendar") }
            tab(.you) { YouScreen() }
                .tabItem { Label("tab.you", systemImage: "person.crop.circle") }
        }
        .sheet(item: sheetBinding, onDismiss: presentationDidDismiss) { route in
            SheetHost(route: route)
                .environment(router)
                .environment(model)
                .environment(\.fadioContext, context)
        }
        .fullScreenCover(item: fullScreenBinding, onDismiss: presentationDidDismiss) { route in
            FullScreenHost(route: route)
                .environment(router)
                .environment(model)
                .environment(\.fadioContext, context)
        }
        .fullScreenCover(item: workoutBinding, onDismiss: presentationDidDismiss) { start in
            LiveWorkoutScreen(start: start)
                .environment(router)
                .environment(model)
                .environment(\.fadioContext, context)
        }
        .onChange(of: wanted) { reconcile() }
        .onAppear { reconcile() }
        .environment(router)
        .environment(\.fadioContext, context)
        .modifier(TodayDomain())
        .modifier(NutritionDomain())
        .modifier(WorkoutDomain())
        .modifier(YouDomain())
        .modifier(SettingsDomain())
        .modifier(SurfacesDomain())
    }

    private var context: FadioContext { model.context ?? FadioContext.stub() }

    /// Un onglet : sa pile de navigation, la capsule de séance et la barre Fadio en bas.
    private func tab<Content: View>(_ tab: AppTab, @ViewBuilder content: () -> Content) -> some View {
        NavigationStack { content() }
            .safeAreaInset(edge: .bottom, spacing: 0) { BottomDock() }
            .tag(tab)
    }

    // MARK: Présentations, une à la fois

    /// Ce que le routeur demande ; la séance en plein écran passe avant le reste.
    private var wanted: ShellPresentation? {
        if let start = router.expandedWorkout { return .workout(start) }
        if let screen = router.fullScreen { return .fullScreen(screen) }
        if let sheet = router.sheet { return .sheet(sheet) }
        return nil
    }

    private var shown: ShellPresentation? {
        if let start = shownWorkout { return .workout(start) }
        if let screen = shownFullScreen { return .fullScreen(screen) }
        if let sheet = shownSheet { return .sheet(sheet) }
        return nil
    }

    private func reconcile() {
        guard !isDismissing, shown != wanted else { return }
        if shown != nil {
            // D'abord retirer ce qui est montré ; la suite partira de `onDismiss`.
            startDismissal()
            shownSheet = nil
            shownFullScreen = nil
            shownWorkout = nil
            return
        }
        switch wanted {
        case .sheet(let route): shownSheet = route
        case .fullScreen(let route): shownFullScreen = route
        case .workout(let start): shownWorkout = start
        case nil: break
        }
    }

    private func startDismissal() {
        isDismissing = true
        dismissalID += 1
        let id = dismissalID
        // Filet : si SwiftUI ne signale pas la fin (présentation jamais montrée), on reprend quand même.
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(900))
            if isDismissing && dismissalID == id { presentationDidDismiss() }
        }
    }

    private func presentationDidDismiss() {
        isDismissing = false
        reconcile()
    }

    /// Fermeture par l'utilisateur (glisser une feuille, `dismiss()`) : le routeur suit.
    private var sheetBinding: Binding<SheetRoute?> {
        Binding(get: { shownSheet }, set: { newValue in
            guard newValue == nil, shownSheet != nil else { return }
            startDismissal()
            shownSheet = nil
            if router.sheet != nil { router.dismissSheet() }
        })
    }

    private var fullScreenBinding: Binding<FullScreenRoute?> {
        Binding(get: { shownFullScreen }, set: { newValue in
            guard newValue == nil, shownFullScreen != nil else { return }
            startDismissal()
            shownFullScreen = nil
            if router.fullScreen != nil { router.dismissFullScreen() }
        })
    }

    /// Fermer la séance sans la terminer la réduit en capsule.
    private var workoutBinding: Binding<WorkoutStart?> {
        Binding(get: { shownWorkout }, set: { newValue in
            guard newValue == nil, shownWorkout != nil else { return }
            startDismissal()
            shownWorkout = nil
            if router.expandedWorkout != nil { router.minimizeWorkout() }
        })
    }
}

private enum ShellPresentation: Hashable {
    case sheet(SheetRoute)
    case fullScreen(FullScreenRoute)
    case workout(WorkoutStart)
}

/// Le bas de chaque onglet : bandeau hors ligne, capsule de séance en cours, barre Fadio.
private struct BottomDock: View {
    @Environment(AppModel.self) private var model
    @Environment(AppRouter.self) private var router

    var body: some View {
        VStack(spacing: 8) {
            if !model.isOnline || model.pendingCount > 0 || model.failedCount > 0 {
                SyncBanner()
            }
            if router.liveWorkout != nil && router.isLiveWorkoutMinimized {
                LiveWorkoutCapsule()
            }
            FadioBar()
        }
        .padding(.horizontal)
        .padding(.bottom, 8)
        .background(.bar)
    }
}

private struct SheetHost: View {
    let route: SheetRoute

    var body: some View {
        switch route {
        case .today(let sheet): TodaySheetView(route: sheet)
        case .nutrition(let sheet): NutritionSheetView(route: sheet)
        case .workout(let sheet): WorkoutSheetView(route: sheet)
        case .you(let sheet): YouSheetView(route: sheet)
        case .settings(let sheet): SettingsSheetView(route: sheet)
        }
    }
}

private struct FullScreenHost: View {
    let route: FullScreenRoute

    var body: some View {
        switch route {
        case .today(let screen): TodayFullScreenView(route: screen)
        case .nutrition(let screen): NutritionFullScreenView(route: screen)
        case .workout(let screen): WorkoutFullScreenView(route: screen)
        }
    }
}
