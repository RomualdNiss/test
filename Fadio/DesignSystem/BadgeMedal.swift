import SwiftUI
import FadioFeatures

/// Un badge, le même partout (profil, liste, célébration, notifications) : le signe de ce qu'on a fait,
/// un contour de la couleur de sa rareté, son palier dessous et « ×5 » s'il est revenu.
/// Tout tient dans son cadre : rien ne dépasse d'une carte ou d'une liste qui défile.
struct BadgeMedal: View {
    enum Look { case earned, locked, mystery }

    let art: BadgeArt
    var tier: BadgeTier?
    var look: Look = .earned
    /// Combien de fois il est revenu.
    var count = 1
    @ScaledMetric private var side: CGFloat

    init(art: BadgeArt, tier: BadgeTier? = nil, look: Look = .earned, count: Int = 1, size: CGFloat = 52) {
        self.art = look == .mystery ? .mystery : art
        self.tier = tier
        self.look = look
        self.count = count
        _side = ScaledMetric(wrappedValue: size, relativeTo: .body)
    }

    var body: some View {
        ZStack {
            Circle().fill(look == .locked ? Color.fadioSurface2 : fill.opacity(0.16))
            Circle().strokeBorder(ring, style: StrokeStyle(lineWidth: side * 0.055, dash: look == .mystery ? [side * 0.1, side * 0.08] : []))
            glyph
        }
        .frame(width: side, height: side)
        .overlay(alignment: .bottom) { number.offset(y: side * 0.14) }
        .padding(.horizontal, side * 0.2)
        .padding(.top, side * 0.12)
        .padding(.bottom, side * 0.16)
        .overlay(alignment: .topTrailing) { times }
        .accessibilityHidden(true)
    }

    @ViewBuilder private var glyph: some View {
        switch art.glyph {
        case .symbol(let name):
            Image(systemName: name)
                .font(.system(size: side * 0.4, weight: .bold))
                .foregroundStyle(ink)
        case .calendar(let day):
            VStack(spacing: 0) {
                (look == .locked ? Color.fadioInk3 : fill)
                    .frame(height: side * 0.13)
                Text(verbatim: day)
                    .font(.system(size: side * 0.3, weight: .black, design: .rounded))
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                    .foregroundStyle(look == .locked ? Color.fadioInk3 : Color.fadioInk)
                    .padding(.horizontal, 2)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .frame(width: side * 0.48, height: side * 0.5)
            .background(Color.fadioSurface)
            .clipShape(RoundedRectangle(cornerRadius: side * 0.1, style: .continuous))
        }
    }

    @ViewBuilder private var number: some View {
        if let text = art.number, look != .mystery {
            Text(verbatim: text)
                .font(.system(size: side * 0.21, weight: .black, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(ink)
                .lineLimit(1)
                .fixedSize()
                .padding(.horizontal, side * 0.1)
                .padding(.vertical, side * 0.02)
                .background(Color.fadioSurface, in: Capsule())
                .overlay(Capsule().strokeBorder(ring, lineWidth: side * 0.03))
        }
    }

    @ViewBuilder private var times: some View {
        if count > 1 {
            Text("you.badges.times \(count)")
                .font(.system(size: max(side * 0.22, 10), weight: .black, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(Color.white)
                .lineLimit(1)
                .fixedSize()
                .padding(.horizontal, side * 0.1)
                .padding(.vertical, side * 0.03)
                .background(Color.fadioVioletFill, in: Capsule())
        }
    }

    private var fill: Color {
        switch art.tint {
        case .effort: return .fadioCoral
        case .water: return .fadioSky
        case .amber: return .fadioAmber
        case .violet: return .fadioViolet
        }
    }

    private var ink: Color {
        if look == .locked { return .fadioInk3 }
        switch art.tint {
        case .effort: return .fadioCoralText
        case .water: return .fadioSkyText
        case .amber: return .fadioAmberText
        case .violet: return .fadioVioletText
        }
    }

    private var ring: Color {
        switch look {
        case .locked: return .fadioTrack
        case .mystery: return .fadioViolet
        case .earned: return tier?.color ?? fill
        }
    }
}

extension BadgeTier {
    /// Les couleurs de la webapp, les mêmes en clair et en sombre.
    var color: Color {
        switch self {
        case .bronze: return Color(red: 180 / 255, green: 120 / 255, blue: 70 / 255)
        case .silver: return Color(red: 150 / 255, green: 160 / 255, blue: 175 / 255)
        case .gold: return Color(red: 220 / 255, green: 170 / 255, blue: 60 / 255)
        case .platinum: return Color(red: 120 / 255, green: 200 / 255, blue: 210 / 255)
        case .legendary: return Color(red: 190 / 255, green: 120 / 255, blue: 235 / 255)
        }
    }

    var name: LocalizedStringKey {
        switch self {
        case .bronze: return "you.badges.tier.bronze"
        case .silver: return "you.badges.tier.silver"
        case .gold: return "you.badges.tier.gold"
        case .platinum: return "you.badges.tier.platinum"
        case .legendary: return "you.badges.tier.legendary"
        }
    }
}
