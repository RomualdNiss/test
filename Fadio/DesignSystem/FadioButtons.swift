import SwiftUI

/// Action principale : capsule violette unie (jamais de dégradé), une seule par écran.
struct FadioPrimaryButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline.weight(.heavy))
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity, minHeight: 52)
            .padding(.horizontal, FadioSpacing.l)
            .background(Color.fadioVioletFill, in: Capsule())
            .opacity(isEnabled ? 1 : 0.45)
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.97 : 1)
            .animation(FadioMotion.snappy, value: configuration.isPressed)
            .contentShape(Capsule())
    }
}

/// Action secondaire : capsule teintée violet, texte violet foncé.
struct FadioSecondaryButtonStyle: ButtonStyle {
    var color: Color = .fadioViolet
    var textColor: Color = .fadioVioletText
    var expands = false
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.subheadline.weight(.heavy))
            .foregroundStyle(textColor)
            .frame(maxWidth: expands ? .infinity : nil, minHeight: 44)
            .padding(.horizontal, FadioSpacing.m)
            .background(color.opacity(configuration.isPressed ? 0.24 : 0.14), in: Capsule())
            .opacity(isEnabled ? 1 : 0.45)
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.97 : 1)
            .animation(FadioMotion.snappy, value: configuration.isPressed)
            .contentShape(Capsule())
    }
}

/// Bouton rond d'icône (en-tête d'écran : coach, recherche, réglages).
struct FadioIconButtonStyle: ButtonStyle {
    var size: CGFloat = 44

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: size * 0.4, weight: .bold))
            .foregroundStyle(.fadioInk)
            .frame(width: size, height: size)
            .background(Color("Surface"), in: Circle())
            .fadioShadow(0.8)
            .opacity(configuration.isPressed ? 0.7 : 1)
            .contentShape(Circle())
    }
}

extension ButtonStyle where Self == FadioPrimaryButtonStyle {
    static var fadioPrimary: FadioPrimaryButtonStyle { FadioPrimaryButtonStyle() }
}

extension ButtonStyle where Self == FadioSecondaryButtonStyle {
    static var fadioSecondary: FadioSecondaryButtonStyle { FadioSecondaryButtonStyle() }
    static var fadioSecondaryWide: FadioSecondaryButtonStyle { FadioSecondaryButtonStyle(expands: true) }
}

extension ButtonStyle where Self == FadioIconButtonStyle {
    static var fadioIcon: FadioIconButtonStyle { FadioIconButtonStyle() }
}
