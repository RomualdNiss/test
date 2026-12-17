import SwiftUI
import FadioCore

/// Écran provisoire : il prouve la chaîne (compilation, String Catalog, couleurs, FadioCore).
/// Il sera remplacé par la structure validée en phase 0.
struct RootView: View {
    var body: some View {
        VStack(spacing: 16) {
            Text("root.title")
                .font(.largeTitle.bold())
                .foregroundStyle(Color("Ink"))
            Text("root.subtitle")
                .font(.body)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            Text(DayKey(date: .now, timeZone: .current).rawValue)
                .font(.footnote.monospacedDigit())
                .foregroundStyle(.secondary)
                .accessibilityLabel(Text("root.today.accessibility"))
        }
        .fontDesign(.rounded)
        .padding()
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color("Background"))
    }
}

#Preview {
    RootView()
}
