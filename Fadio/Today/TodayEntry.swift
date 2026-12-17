import SwiftUI
import FadioFeatures

// Points d'entrée du domaine Aujourd'hui / Semaine / barre Fadio (agent « Today »).
// Les noms et signatures sont un contrat avec la coquille (Fadio/Shell) : ne pas les changer.

/// Onglet Aujourd'hui.
struct TodayScreen: View {
    var body: some View { PlaceholderView(symbol: "sun.max") }
}

/// Onglet Semaine.
struct WeekScreen: View {
    var body: some View { PlaceholderView(symbol: "calendar") }
}

/// La barre Fadio, en bas de chaque onglet.
struct FadioBar: View {
    var body: some View { EmptyView() }
}

struct TodaySheetView: View {
    let route: TodaySheet
    var body: some View { PlaceholderView(symbol: "sun.max") }
}

struct TodayFullScreenView: View {
    let route: TodayFullScreen
    var body: some View { PlaceholderView(symbol: "sparkles") }
}

/// Posé une fois à la racine connectée : objets partagés du domaine, tâches de fond.
struct TodayDomain: ViewModifier {
    func body(content: Content) -> some View { content }
}
