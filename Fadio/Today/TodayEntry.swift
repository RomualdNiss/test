import SwiftUI
import FadioFeatures

// Points d'entrée du domaine Aujourd'hui / Semaine / barre Fadio (agent « Today »).
// Les noms et signatures sont un contrat avec la coquille (Fadio/Shell) : ne pas les changer.

/// Onglet Aujourd'hui.
struct TodayScreen: View {
    var body: some View { TodayTabView() }
}

/// Onglet Semaine.
struct WeekScreen: View {
    var body: some View { WeekTabView() }
}

/// La barre Fadio, en bas de chaque onglet.
struct FadioBar: View {
    var body: some View { FadioBarView() }
}

struct TodaySheetView: View {
    let route: TodaySheet

    var body: some View {
        switch route {
        case .water(let day): WaterSheet(day: day)
        case .weight(let day): WeightSheet(day: day)
        case .recovery(let day): RecoverySheet(day: day)
        case .draft(let id): DraftSheet(id: id)
        case .dataQuality: DataQualitySheet()
        case .actions: ActionPanelSheet()
        case .insight(let periodStart): InsightSheet(periodStart: periodStart)
        }
    }
}

struct TodayFullScreenView: View {
    let route: TodayFullScreen

    var body: some View {
        switch route {
        case .celebration(let id): CelebrationView(id: id)
        }
    }
}

/// Posé une fois à la racine connectée : modèles partagés du domaine, célébrations, envoi à la mise en veille.
@MainActor
struct TodayDomain: ViewModifier {
    @Environment(AppModel.self) private var app
    @Environment(\.scenePhase) private var scenePhase
    @State private var holder = TodayServicesHolder()

    func body(content: Content) -> some View {
        let services = holder.services(for: app)
        content
            .environment(services.today)
            .environment(services.bar)
            .environment(services.celebrations)
            .task {
                await services.celebrations.check()
            }
            .onChange(of: scenePhase) { _, phase in
                switch phase {
                case .active:
                    Task {
                        await services.today.load()
                        await services.celebrations.check()
                    }
                case .background:
                    // Ce qui attendait l'annulation part avant que l'app soit suspendue.
                    Task { await services.bar.commitNow() }
                default:
                    break
                }
            }
    }
}
