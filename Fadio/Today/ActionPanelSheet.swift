import SwiftUI
import FadioFeatures

/// Le panneau d'actions, ouvert par l'accessoire du bas : la barre Fadio en tête (phrase, chiffre ou photo),
/// puis les gestes rapides et les raccourcis de l'ancien menu « + » (bilan, incohérences, recherche).
struct ActionPanelSheet: View {
    @Environment(AppRouter.self) private var router
    @Environment(TodayModel.self) private var today
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize

    private var columns: [GridItem] {
        // Deux colonnes, une seule aux tailles d'accessibilité.
        let count = typeSize.isAccessibilitySize ? 1 : 2
        return Array(repeating: GridItem(.flexible(), spacing: FadioSpacing.s), count: count)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: FadioSpacing.l) {
                    VStack(alignment: .leading, spacing: FadioSpacing.xs) {
                        FadioBar()
                        Text("today.panel.hint")
                            .font(.footnote)
                            .foregroundStyle(.fadioInk2)
                            .fixedSize(horizontal: false, vertical: true)
                    }

                    FadioSectionHeader("today.panel.quick")
                    LazyVGrid(columns: columns, spacing: FadioSpacing.s) {
                        tile("actions.meal", detail: "today.panel.meal.detail", symbol: "fork.knife", color: .fadioCoral) {
                            router.present(.nutrition(.logMeal(day: today.day, slotKey: nil, query: nil)))
                        }
                        tile("actions.photo", detail: "today.panel.photo.detail", symbol: "camera.fill", color: .fadioViolet) {
                            router.present(.nutrition(.camera(day: today.day, slotKey: nil, mode: .auto)))
                        }
                        tile("actions.water", detail: "today.panel.water.detail", symbol: "drop.fill", color: .fadioSky) {
                            router.present(.today(.water(day: today.day)))
                        }
                        tile("actions.weight", detail: "today.panel.weight.detail", symbol: "scalemass.fill", color: .fadioViolet) {
                            router.present(.today(.weight(day: today.day)))
                        }
                        tile("actions.recovery", detail: "today.panel.recovery.detail", symbol: "bed.double.fill", color: .fadioSky) {
                            router.present(.today(.recovery(day: today.day)))
                        }
                        tile("actions.workout", detail: "today.panel.workout.detail", symbol: "figure.strengthtraining.traditional", color: .fadioCoral) {
                            router.dismissSheet()
                            SurfaceInbox.shared.receive(.startWorkout)
                        }
                    }

                    FadioSectionHeader("today.panel.more")
                    VStack(spacing: 0) {
                        row("today.menu.insights", symbol: "text.bubble.fill", color: .fadioViolet) {
                            router.present(.today(.insight(periodStart: nil)))
                        }
                        Divider().padding(.leading, 56)
                        row("today.menu.dataQuality", symbol: "checkmark.shield.fill", color: .fadioSuccess, badge: today.openIssues.count) {
                            router.present(.today(.dataQuality))
                        }
                        Divider().padding(.leading, 56)
                        row("today.panel.search", symbol: "magnifyingglass", color: .fadioInk2) {
                            router.dismissSheet()
                            router.show(.search)
                        }
                    }
                    .background(.fadioSurface, in: RoundedRectangle(cornerRadius: FadioRadius.card, style: .continuous))
                }
                .padding(FadioSpacing.m)
            }
            .background(.fadioBackground)
            .navigationTitle(Text("today.panel.title"))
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

    private func tile(_ title: LocalizedStringKey, detail: LocalizedStringKey, symbol: String, color: Color,
                      action: @escaping () -> Void) -> some View {
        Button {
            Haptics.tap()
            action()
        } label: {
            HStack(alignment: .top, spacing: FadioSpacing.s) {
                FadioIconBadge(systemName: symbol, color: color, size: 36)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(.fadioInk)
                        .fixedSize(horizontal: false, vertical: true)
                    Text(detail)
                        .font(.caption)
                        .foregroundStyle(.fadioInk2)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
            }
            .padding(FadioSpacing.s)
            .frame(maxWidth: .infinity, minHeight: 72, alignment: .topLeading)
            .background(.fadioSurface, in: RoundedRectangle(cornerRadius: FadioRadius.control, style: .continuous))
            .contentShape(RoundedRectangle(cornerRadius: FadioRadius.control, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
    }

    private func row(_ title: LocalizedStringKey, symbol: String, color: Color, badge: Int = 0,
                     action: @escaping () -> Void) -> some View {
        Button {
            Haptics.tap()
            action()
        } label: {
            HStack(spacing: FadioSpacing.s) {
                FadioIconBadge(systemName: symbol, color: color, size: 32)
                Text(title)
                    .font(.body.weight(.semibold))
                    .foregroundStyle(.fadioInk)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if badge > 0 {
                    Text(verbatim: "\(badge)")
                        .font(.caption.weight(.bold).monospacedDigit())
                        .foregroundStyle(.fadioCoralText)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 2)
                        .background(Color.fadioCoral.opacity(0.15), in: Capsule())
                        .accessibilityLabel(Text("today.panel.issues \(badge)"))
                }
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(.fadioInk3)
                    .accessibilityHidden(true)
            }
            .padding(.horizontal, FadioSpacing.s)
            .frame(minHeight: 52)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
