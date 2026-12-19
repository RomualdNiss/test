import SwiftUI

/// Les variantes de carte du tableau de bord.
enum FadioCardStyle {
    /// Surface blanche (ou sombre), ombre douce : la carte de tous les jours.
    case plain
    /// Surface légèrement teintée par une couleur de donnée (eau, effort…).
    case tinted(Color)
    /// Dégradé de la marque, texte blanc : une seule par écran.
    case hero
}

/// Une carte FADIO : marges, coins et fond communs à tous les écrans.
struct FadioCard<Content: View>: View {
    private let style: FadioCardStyle
    private let padding: CGFloat
    private let spacing: CGFloat
    private let content: Content

    init(
        style: FadioCardStyle = .plain,
        padding: CGFloat = FadioSpacing.m,
        spacing: CGFloat = FadioSpacing.s,
        @ViewBuilder content: () -> Content
    ) {
        self.style = style
        self.padding = padding
        self.spacing = spacing
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: spacing) { content }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(padding)
            .foregroundStyle(isHero ? Color.white : Color("Ink"))
            .background { background }
            .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
            .fadioShadow(isHero ? 1.6 : 1)
    }

    private var isHero: Bool {
        if case .hero = style { return true }
        return false
    }

    private var radius: CGFloat { isHero ? FadioRadius.hero : FadioRadius.card }

    @ViewBuilder private var background: some View {
        switch style {
        case .plain:
            Color("Surface")
        case .tinted(let color):
            ZStack {
                Color("Surface")
                color.opacity(0.10)
            }
        case .hero:
            LinearGradient.fadio
        }
    }
}

/// Titre de section au-dessus d'un groupe de cartes, avec une action facultative à droite.
struct FadioSectionHeader<Trailing: View>: View {
    private let title: LocalizedStringKey
    private let trailing: Trailing

    init(_ title: LocalizedStringKey, @ViewBuilder trailing: () -> Trailing) {
        self.title = title
        self.trailing = trailing()
    }

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title)
                .font(.title3.weight(.heavy))
                .foregroundStyle(.fadioInk)
                .accessibilityAddTraits(.isHeader)
            Spacer(minLength: FadioSpacing.xs)
            trailing
                .font(.subheadline.weight(.bold))
        }
        .padding(.top, FadioSpacing.xs)
    }
}

extension FadioSectionHeader where Trailing == EmptyView {
    init(_ title: LocalizedStringKey) {
        self.init(title) { EmptyView() }
    }
}

/// Pastille d'icône colorée (en-tête de carte, ligne de liste).
struct FadioIconBadge: View {
    let systemName: String
    var color: Color = .fadioViolet
    var size: CGFloat = 28

    var body: some View {
        Image(systemName: systemName)
            .font(.system(size: size * 0.5, weight: .bold))
            .foregroundStyle(color)
            .frame(width: size, height: size)
            .background(color.opacity(0.15), in: RoundedRectangle(cornerRadius: size * 0.32, style: .continuous))
            .accessibilityHidden(true)
    }
}
