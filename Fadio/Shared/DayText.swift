import SwiftUI
import FadioFeatures

extension FadioContext {
    /// Une date écrite dans le fuseau du profil. `Text(_:format:)` ignore le fuseau du style et prend celui de
    /// l'iPhone : en voyage, minuit à Paris s'y lisait la veille (le journal décalé d'un jour, « Novembre » en décembre).
    func dayText(_ date: Date, _ format: Date.FormatStyle) -> Text {
        var style = format
        style.timeZone = timeZone()
        // Toujours seule sur sa ligne : « Décembre 2026 », avec sa majuscule.
        let text = date.formatted(style)
        return Text(verbatim: text.prefix(1).uppercased() + text.dropFirst())
    }
}
