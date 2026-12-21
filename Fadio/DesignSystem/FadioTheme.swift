import SwiftUI

// Direction artistique : docs/redesign/03-direction-artistique.md (maquettes : docs/redesign/index.html).
// Rôles : violet = action, énergie, lipides ; corail = effort, protéines ; bleu = eau, glucides ;
// ambre = séries et badges (jamais une macro) ; vert = un ÉTAT atteint, jamais une action.
// « …Fill » remplit (anneaux, jauges, pastilles) ; sans suffixe, la teinte se lit en texte (≥ 4,5:1).

extension ShapeStyle where Self == Color {
    static var fadioViolet: Color { Color("Violet") }
    static var fadioVioletText: Color { Color("VioletText") }
    static var fadioCoral: Color { Color("CoralFill") }
    static var fadioCoralText: Color { Color("Coral") }
    static var fadioSky: Color { Color("SkyFill") }
    static var fadioSkyText: Color { Color("Sky") }
    static var fadioAmber: Color { Color("AmberFill") }
    static var fadioAmberText: Color { Color("Amber") }
    static var fadioSuccess: Color { Color("SuccessFill") }
    static var fadioSuccessText: Color { Color("Success") }

    static var fadioBackground: Color { Color("Background") }
    static var fadioSurface: Color { Color("Surface") }
    static var fadioSurface2: Color { Color("Surface2") }
    static var fadioInk: Color { Color("Ink") }
    static var fadioInk2: Color { Color("Ink2") }
    static var fadioInk3: Color { Color("Ink3") }
    static var fadioLine: Color { Color("Line") }
    static var fadioTrack: Color { Color("Track") }
}

/// Les trois macros gardent toujours la même couleur, partout dans l'app.
enum MacroKind: CaseIterable {
    case protein, carbs, fat

    var fill: Color {
        switch self {
        case .protein: .fadioCoral
        case .carbs: .fadioSky
        case .fat: .fadioViolet
        }
    }

    var text: Color {
        switch self {
        case .protein: .fadioCoralText
        case .carbs: .fadioSkyText
        case .fat: .fadioVioletText
        }
    }
}

extension LinearGradient {
    /// Le dégradé de la marque (violet → corail), réservé aux héros et à l'action principale.
    static var fadio: LinearGradient {
        LinearGradient(
            colors: [Color("Violet"), Color("GradientMid"), Color("CoralFill")],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
    }
}

/// Grille de 4 pt.
enum FadioSpacing {
    static let xxs: CGFloat = 4
    static let xs: CGFloat = 8
    static let s: CGFloat = 12
    static let m: CGFloat = 16
    static let l: CGFloat = 20
    static let xl: CGFloat = 24
    static let xxl: CGFloat = 32
}

/// Trois rayons seulement : contrôle, carte, héros.
enum FadioRadius {
    static let control: CGFloat = 12
    static let card: CGFloat = 20
    static let hero: CGFloat = 28
}

/// Ressorts communs : une seule façon de bouger dans toute l'app.
enum FadioMotion {
    static let snappy = Animation.spring(response: 0.32, dampingFraction: 0.78)
    static let smooth = Animation.spring(response: 0.55, dampingFraction: 0.86)
    static let fill = Animation.spring(response: 0.9, dampingFraction: 0.85)
}

/// Ombre douce en clair ; rien en sombre (les surfaces se détachent par leur teinte).
struct FadioShadow: ViewModifier {
    @Environment(\.colorScheme) private var colorScheme
    var strength: Double = 1

    func body(content: Content) -> some View {
        content
            .shadow(color: colorScheme == .dark ? .clear : Color.black.opacity(0.04 * strength), radius: 1, y: 1)
            .shadow(
                color: colorScheme == .dark ? .clear : Color(red: 46 / 255, green: 32 / 255, blue: 120 / 255).opacity(0.07 * strength),
                radius: 12,
                y: 8
            )
    }
}

extension View {
    func fadioShadow(_ strength: Double = 1) -> some View {
        modifier(FadioShadow(strength: strength))
    }
}

extension View {
    /// Form ou List groupée aux couleurs de l'app : fond FADIO au lieu du gris système.
    /// Les lignes, elles, prennent `Color.fadioSurface` via `.listRowBackground` posé sur chaque `Section`
    /// (sinon le système garde `secondarySystemGroupedBackground`, gris neutre en sombre).
    func fadioGroupedBackground() -> some View {
        scrollContentBackground(.hidden)
            .background(Color.fadioBackground.ignoresSafeArea())
    }
}
