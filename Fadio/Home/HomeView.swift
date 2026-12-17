import SwiftUI
import FadioCore

/// Accueil provisoire du socle : la journée calculée par le serveur et l'ajout d'eau hors ligne.
/// La structure validée en phase 0 (barre Fadio, carte « Maintenant », fil) viendra à l'étape suivante.
struct HomeView: View {
    @Environment(AppModel.self) private var app
    @State private var day: DaySummary?
    @State private var loadError: String?
    @State private var optimisticWater: Double = 0
    @State private var waterTaps = 0
    @State private var actionError: String?
    @State private var showSettings = false

    private static let waterStep = 0.25

    var body: some View {
        NavigationStack {
            content
                .navigationTitle(Text("home.title"))
                .toolbar {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button {
                            showSettings = true
                        } label: {
                            Image(systemName: "person.crop.circle")
                                .font(.title2)
                                .frame(minWidth: 44, minHeight: 44)
                        }
                        .accessibilityLabel(Text("settings.title"))
                    }
                }
                .safeAreaInset(edge: .top) {
                    if !app.isOnline {
                        OfflineBanner(pendingCount: app.pendingCount)
                    }
                }
                .background(Color("Background"))
                .sheet(isPresented: $showSettings) { SettingsView() }
                .alert(Text("state.error.title"), isPresented: Binding(get: { actionError != nil }, set: { if !$0 { actionError = nil } })) {
                    Button("action.ok", role: .cancel) {}
                } message: {
                    Text(verbatim: actionError ?? "")
                }
        }
        .task(id: app.syncGeneration) { await load() }
    }

    @ViewBuilder
    private var content: some View {
        if let day {
            ScrollView {
                VStack(spacing: 16) {
                    EnergyCard(day: day)
                    WaterCard(
                        liters: (day.entry?.water ?? 0) + optimisticWater,
                        goal: day.goals?.hydration,
                        add: { Task { await addWater() } }
                    )
                    .sensoryFeedback(.success, trigger: waterTaps)
                }
                .padding()
            }
            .refreshable { await load() }
        } else if let loadError {
            ErrorStateView(message: loadError) { await load() }
        } else {
            LoadingStateView()
        }
    }

    private func load() async {
        do {
            let fresh: DaySummary = try await app.api.send(Endpoints.day())
            day = fresh
            loadError = nil
            // Les ajouts en attente sont encore dans la file : on ne les efface qu'une fois partis.
            if app.pendingCount == 0 { optimisticWater = 0 }
        } catch {
            if day == nil { loadError = error.userMessage }
        }
    }

    private func addWater() async {
        optimisticWater += Self.waterStep
        waterTaps += 1
        do {
            try await app.enqueue(
                Endpoints.logWater(liters: Self.waterStep, on: app.today),
                label: String(localized: "home.water.queueLabel")
            )
        } catch {
            optimisticWater -= Self.waterStep
            actionError = error.userMessage
        }
    }
}

private struct EnergyCard: View {
    let day: DaySummary
    /// Suit Dynamic Type, comme le reste du texte.
    @ScaledMetric(relativeTo: .largeTitle) private var heroSize: CGFloat = 56

    var body: some View {
        VStack(spacing: 12) {
            if let remaining = day.status?.kcalIn?.remaining {
                Text(verbatim: Format.whole(remaining))
                    .font(.system(size: heroSize, weight: .bold, design: .rounded).monospacedDigit())
                    .foregroundStyle(Color("Ink"))
                Text("home.kcal.remaining")
                    .foregroundStyle(.secondary)
            } else if let goal = day.goals?.kcalIn {
                Text(verbatim: Format.whole(goal))
                    .font(.system(size: heroSize, weight: .bold, design: .rounded).monospacedDigit())
                Text("home.kcal.goal")
                    .foregroundStyle(.secondary)
            }
            if let bonus = day.goals?.kcalInAdaptiveBonus, bonus > 0 {
                Text("home.kcal.bonus \(Format.whole(bonus))")
                    .font(.footnote)
                    .foregroundStyle(Color("Success"))
            }
            HStack(spacing: 12) {
                MacroPill(titleKey: "macro.protein", value: day.entry?.p, goal: day.goals?.macros?.proteinGoal, color: Color("AccentColor"))
                MacroPill(titleKey: "macro.carbs", value: day.entry?.c, goal: day.goals?.macros?.carbsGoal, color: Color("Sky"))
                MacroPill(titleKey: "macro.fat", value: day.entry?.f, goal: day.goals?.macros?.fatGoal, color: Color("Coral"))
            }
        }
        .frame(maxWidth: .infinity)
        .padding()
        .background(Color("Surface"), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}

private struct MacroPill: View {
    let titleKey: LocalizedStringKey
    let value: Double?
    let goal: Double?
    let color: Color

    var body: some View {
        VStack(spacing: 4) {
            Text(titleKey)
                .font(.caption.weight(.semibold))
                .foregroundStyle(color)
            Text(verbatim: goal.map { "\(Format.whole(value ?? 0)) / \(Format.grams($0))" } ?? Format.grams(value ?? 0))
                .font(.footnote.monospacedDigit())
        }
        .frame(maxWidth: .infinity)
    }
}

private struct WaterCard: View {
    let liters: Double
    let goal: Double?
    let add: () -> Void

    var body: some View {
        HStack(spacing: 16) {
            VStack(alignment: .leading, spacing: 8) {
                Text("home.water.title")
                    .font(.headline)
                Text(verbatim: goal.map { "\(Format.liters(liters)) / \(Format.liters($0))" } ?? Format.liters(liters))
                    .font(.title3.monospacedDigit())
                if let goal, goal > 0 {
                    ProgressView(value: min(liters, goal), total: goal)
                        .tint(liters >= goal ? Color("Success") : Color("Sky"))
                        .accessibilityHidden(true)
                }
            }
            Spacer(minLength: 0)
            Button(action: add) {
                Text("home.water.add")
                    .font(.headline)
                    .frame(minWidth: 64, minHeight: 44)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .accessibilityHint(Text("home.water.addHint"))
        }
        .padding()
        .background(Color("Surface"), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    }
}
