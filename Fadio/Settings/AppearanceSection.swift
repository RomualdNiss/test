import SwiftUI
import WidgetKit
import FadioFeatures

/// Réglages › Apparence : clair, sombre ou comme l'iPhone. Trois vignettes qui montrent le résultat.
struct AppearanceSection: View {
    @AppStorage(AppearancePreference.storageKey) private var stored = AppearancePreference.initial.rawValue

    @AppStorage(AppearancePreference.widgetStorageKey, store: FadioShared.defaults) private var widgetStored = AppearancePreference.system.rawValue

    private var selection: AppearancePreference { AppearancePreference(stored: stored) }

    var body: some View {
        Section {
            HStack(spacing: FadioSpacing.s) {
                ForEach(AppearancePreference.allCases, id: \.self) { choice in
                    Button {
                        Haptics.selection()
                        withAnimation(FadioMotion.snappy) { stored = choice.rawValue }
                    } label: {
                        AppearanceTile(choice: choice, isSelected: selection == choice)
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(selection == choice ? .isSelected : [])
                }
            }
            .padding(.vertical, FadioSpacing.xs)
            // Repère des tests UI (capture Réglages › Apparence) ; les vignettes restent des boutons distincts.
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("settings.appearance")
            Picker("settings.appearance.widgets", selection: $widgetStored) {
                Text("settings.appearance.system").tag(AppearancePreference.system.rawValue)
                Text("settings.appearance.light").tag(AppearancePreference.light.rawValue)
                Text("settings.appearance.dark").tag(AppearancePreference.dark.rawValue)
            }
            .tint(Color.fadioInk2)
            .onChange(of: widgetStored) { _, _ in WidgetCenter.shared.reloadAllTimelines() }
        } header: {
            Text("settings.section.appearance")
        } footer: {
            Text("settings.appearance.footer")
        }
        .listRowBackground(Color.fadioSurface)
    }
}

private struct AppearanceTile: View {
    let choice: AppearancePreference
    let isSelected: Bool

    var body: some View {
        VStack(spacing: FadioSpacing.xs) {
            preview
                .frame(height: 64)
                .clipShape(RoundedRectangle(cornerRadius: FadioRadius.control, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: FadioRadius.control, style: .continuous)
                        .strokeBorder(isSelected ? Color.fadioViolet : Color.fadioLine, lineWidth: isSelected ? 2.5 : 1)
                }
            HStack(spacing: 4) {
                Image(systemName: checkSymbol)
                    .foregroundStyle(isSelected ? Color.fadioViolet : Color.fadioInk3)
                    .accessibilityHidden(true)
                Text(title)
                    .font(.subheadline.weight(isSelected ? .semibold : .regular))
                    .foregroundStyle(Color.fadioInk)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
        }
        .frame(maxWidth: .infinity, minHeight: 44)
        .contentShape(Rectangle())
    }

    private var checkSymbol: String { isSelected ? "checkmark.circle.fill" : "circle" }

    private var title: LocalizedStringKey {
        switch choice {
        case .light: return "settings.appearance.light"
        case .dark: return "settings.appearance.dark"
        case .system: return "settings.appearance.system"
        }
    }

    /// Une mini-carte dans les couleurs du thème (moitié-moitié pour « Système »).
    @ViewBuilder
    private var preview: some View {
        switch choice {
        case .light: miniature(.light)
        case .dark: miniature(.dark)
        case .system:
            HStack(spacing: 0) {
                miniature(.light)
                miniature(.dark)
            }
        }
    }

    private func miniature(_ scheme: ColorScheme) -> some View {
        ZStack(alignment: .topLeading) {
            Color.fadioBackground
            VStack(alignment: .leading, spacing: 4) {
                Capsule().fill(Color.fadioVioletFill).frame(width: 28, height: 8)
                RoundedRectangle(cornerRadius: 4).fill(Color.fadioSurface).frame(height: 14)
                RoundedRectangle(cornerRadius: 4).fill(Color.fadioSurface).frame(width: 30, height: 14)
            }
            .padding(8)
        }
        .environment(\.colorScheme, scheme)
        .accessibilityHidden(true)
    }
}
