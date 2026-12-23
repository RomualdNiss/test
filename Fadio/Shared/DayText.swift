import SwiftUI
import FadioFeatures

extension FadioContext {
    /// Une date écrite dans le fuseau du profil. `Text(_:format:)` ignore le fuseau du style et prend celui de
    /// l'iPhone : en voyage, minuit à Paris s'y lisait la veille (le journal décalé d'un jour, « Novembre » en décembre).
    func dayText(_ date: Date, _ format: Date.FormatStyle) -> Text {
        var style = format
        style.timeZone = timeZone()
        return Text(verbatim: date.formatted(style))
    }
}
