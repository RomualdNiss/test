import SwiftUI
import FadioFeatures

/// Onglet Nutrition : l'énergie et les macros du jour, les repas, et les raccourcis (photo, recettes, mes aliments).
/// Base du lot navigation ; le journal par repas détaillé arrive avec le lot Nutrition.
struct NutritionScreen: View {
    @Environment(TodayModel.self) private var today
    @Environment(AppModel.self) private var app
    @Environment(AppRouter.self) private var router

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: FadioSpacing.m) {
                if let ring = today.ring {
                    EnergyRingCard(ring: ring)
                } else if today.summary.value == nil, let error = today.summary.error {
                    ErrorStateView(message: error.userMessage) { await today.load() }
                        .frame(minHeight: 240)
                } else if today.summary.value == nil {
                    LoadingStateView()
                        .frame(minHeight: 240)
                }
                shortcuts
                DayFeedSection()
            }
            .padding(.horizontal)
            .padding(.bottom, FadioSpacing.xl)
        }
        .background(.fadioBackground)
        .navigationTitle(Text("tab.nutrition"))
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button {
                    router.present(.nutrition(.logMeal(day: today.day, slotKey: nil, query: nil)))
                } label: {
                    Image(systemName: "plus")
                }
                .accessibilityLabel(Text("today.add.meal"))
            }
        }
        .task(id: app.syncGeneration) { await today.load() }
        .refreshable { await today.load() }
    }

    private var shortcuts: some View {
        HStack(spacing: FadioSpacing.s) {
            shortcut("actions.photo", symbol: "camera.fill") {
                router.present(.nutrition(.camera(day: today.day, slotKey: nil, mode: .auto)))
            }
            shortcut("nutrition.home.recipes", symbol: "book.fill") { router.present(.nutrition(.recipes)) }
            shortcut("nutrition.home.myFoods", symbol: "star.fill") { router.present(.nutrition(.myFoods)) }
        }
    }

    private func shortcut(_ title: LocalizedStringKey, symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: symbol)
                .font(.footnote.weight(.semibold))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .frame(maxWidth: .infinity, minHeight: 44)
        }
        .buttonStyle(.fadioSecondaryWide)
    }
}
