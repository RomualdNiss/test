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

/// Petit bouton en pastille, sur une ligne de liste ou au pied d'une carte : du texte court, toujours sur une ligne.
/// La pastille est basse, la zone à toucher garde 44 pt.
struct FadioPillButtonStyle: ButtonStyle {
    enum Look { case filled, tinted, quiet }
    var look: Look = .tinted
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .fadioPill(look, pressed: configuration.isPressed)
            .opacity(isEnabled ? 1 : 0.45)
            .frame(minHeight: 44)
            .contentShape(Rectangle())
    }
}

extension View {
    /// L'habillage d'une pastille, aussi pour un simple statut (« Envoyée »).
    func fadioPill(_ look: FadioPillButtonStyle.Look, pressed: Bool = false) -> some View {
        let text: Color
        let fill: Color
        switch look {
        case .filled:
            text = .white
            fill = .fadioVioletFill.opacity(pressed ? 0.8 : 1)
        case .tinted:
            text = .fadioVioletText
            fill = .fadioViolet.opacity(pressed ? 0.24 : 0.14)
        case .quiet:
            text = .fadioInk2
            fill = .fadioSurface2.opacity(pressed ? 0.6 : 1)
        }
        return font(.footnote.weight(.bold))
            .foregroundStyle(text)
            .lineLimit(1)
            .fixedSize()
            .padding(.horizontal, FadioSpacing.s)
            .padding(.vertical, 7)
            .background(fill, in: Capsule())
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

extension ButtonStyle where Self == FadioPillButtonStyle {
    static var fadioPill: FadioPillButtonStyle { FadioPillButtonStyle() }
    static var fadioPillFilled: FadioPillButtonStyle { FadioPillButtonStyle(look: .filled) }
    static var fadioPillQuiet: FadioPillButtonStyle { FadioPillButtonStyle(look: .quiet) }
}

extension ButtonStyle where Self == FadioIconButtonStyle {
    static var fadioIcon: FadioIconButtonStyle { FadioIconButtonStyle() }
}
