import SwiftUI
import FadioFeatures

/// L'app une fois connecté : trois onglets, la barre Fadio en bas, les feuilles et plein écrans pilotés par le routeur.
/// Chaque domaine fournit ses vues d'entrée (voir docs/ARCHITECTURE.md, « Coquille et points d'entrée »).
struct MainShell: View {
    @Environment(AppModel.self) private var model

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
        .sheet(item: $router.sheet) { route in
            SheetHost(route: route)
                .environment(router)
                .environment(model)
                .environment(\.fadioContext, context)
        }
        .fullScreenCover(item: $router.fullScreen) { route in
            FullScreenHost(route: route)
                .environment(router)
                .environment(model)
                .environment(\.fadioContext, context)
        }
        .fullScreenCover(item: liveWorkoutBinding) { start in
            LiveWorkoutScreen(start: start)
                .environment(router)
                .environment(model)
                .environment(\.fadioContext, context)
        }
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

    /// La séance en plein écran ; réduite, elle passe en capsule.
    private var liveWorkoutBinding: Binding<WorkoutStart?> {
        Binding(
            get: { router.expandedWorkout },
            set: { newValue in if newValue == nil { router.minimizeWorkout() } }
        )
    }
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
