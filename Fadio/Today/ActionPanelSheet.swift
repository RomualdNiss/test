import SwiftUI
import FadioFeatures

/// Le panneau d'actions, ouvert par l'accessoire du bas : gestes rapides et barre Fadio (phrase, chiffre ou photo).
struct ActionPanelSheet: View {
    @Environment(AppRouter.self) private var router
    @Environment(TodayModel.self) private var today
    @Environment(\.dismiss) private var dismiss

    private let columns = [GridItem(.adaptive(minimum: 96), spacing: FadioSpacing.s)]

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: FadioSpacing.xl) {
                    LazyVGrid(columns: columns, spacing: FadioSpacing.s) {
                        tile("actions.meal", symbol: "fork.knife", color: .fadioCoral) {
                            router.present(.nutrition(.logMeal(day: today.day, slotKey: nil, query: nil)))
                        }
                        tile("actions.photo", symbol: "camera.fill", color: .fadioViolet) {
                            router.present(.nutrition(.camera(day: today.day, slotKey: nil, mode: .auto)))
                        }
                        tile("actions.water", symbol: "drop.fill", color: .fadioSky) {
                            router.present(.today(.water(day: today.day)))
                        }
                        tile("actions.weight", symbol: "scalemass.fill", color: .fadioViolet) {
                            router.present(.today(.weight(day: today.day)))
                        }
                        tile("actions.recovery", symbol: "bed.double.fill", color: .fadioSky) {
                            router.present(.today(.recovery(day: today.day)))
                        }
                        tile("actions.workout", symbol: "figure.strengthtraining.traditional", color: .fadioCoral) {
                            router.dismissSheet()
                            SurfaceInbox.shared.receive(.startWorkout)
                        }
                    }
                    FadioBar()
                }
                .padding()
            }
            .background(.fadioBackground)
            .navigationTitle(Text("actions.title"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("action.done") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }

    private func tile(_ title: LocalizedStringKey, symbol: String, color: Color, action: @escaping () -> Void) -> some View {
        Button {
            Haptics.tap()
            action()
        } label: {
            VStack(spacing: FadioSpacing.xs) {
                FadioIconBadge(systemName: symbol, color: color, size: 40)
                Text(title)
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.fadioInk)
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
            }
            .frame(maxWidth: .infinity, minHeight: 88)
            .background(.fadioSurface, in: RoundedRectangle(cornerRadius: FadioRadius.control, style: .continuous))
        }
        .buttonStyle(.plain)
    }
}
