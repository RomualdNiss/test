import SwiftUI

/// Remplaçant provisoire d'un écran pas encore écrit (les points d'entrée commencent ainsi).
struct PlaceholderView: View {
    let symbol: String

    var body: some View {
        ContentUnavailableView("shell.placeholder", systemImage: symbol)
    }
}
