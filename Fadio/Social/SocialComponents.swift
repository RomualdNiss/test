import SwiftUI
import UIKit
import CoreImage.CIFilterBuiltins
import FadioFeatures

// Composants du domaine Social (lot 5) : réactions, tracé de course, QR code, stockage des défis.

/// Une réaction par personne : un appui dit bravo (ou retire ma réaction), un appui long propose les autres.
/// À côté, les réactions reçues et leur total.
struct SocialReactionBar: View {
    let reactions: ReactionSummary
    /// La réaction voulue, nil pour la retirer.
    let react: (ReactionType?) -> Void

    var body: some View {
        let mine = reactions.myReaction
        HStack(spacing: FadioSpacing.xs) {
            Menu {
                ForEach(reactions.choices, id: \.self) { type in
                    Button {
                        choose(type == mine ? nil : type)
                    } label: {
                        Label {
                            Text(YouReactionStyle.name(type))
                        } icon: {
                            Image(uiImage: SocialReactionSymbol.image(type))
                        }
                    }
                }
            } label: {
                HStack(spacing: FadioSpacing.xxs) {
                    Group {
                        if let mine {
                            Text(verbatim: SocialReactionSymbol.emoji(mine))
                        } else {
                            Image(systemName: "hands.clap")
                        }
                    }
                    .accessibilityHidden(true)
                    Text(YouReactionStyle.name(mine ?? .like))
                        .lineLimit(1)
                }
                .font(.subheadline.weight(.bold))
                .foregroundStyle(mine != nil ? Color.fadioVioletText : Color.fadioInk2)
                .padding(.horizontal, FadioSpacing.s)
                .frame(minWidth: 44, minHeight: 44)
                .background(mine != nil ? Color.fadioViolet.opacity(0.16) : Color.fadioSurface2, in: Capsule())
                .contentShape(Capsule())
            } primaryAction: {
                choose(mine == nil ? .like : nil)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text(YouReactionStyle.name(mine ?? .like)))
            .accessibilityAddTraits(mine != nil ? .isSelected : [])
            .accessibilityHint(Text("you.reaction.hint"))
            if reactions.total > 0 {
                HStack(spacing: 2) {
                    ForEach(ReactionType.allCases.filter { reactions.count(for: $0) > 0 }, id: \.self) { type in
                        Text(verbatim: SocialReactionSymbol.emoji(type))
                            .font(.footnote)
                    }
                    Text(reactions.total, format: .number)
                        .font(.subheadline.weight(.bold).monospacedDigit())
                        .foregroundStyle(.fadioInk2)
                        .padding(.leading, 2)
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(Text("you.reaction.count \(reactions.total)"))
            }
        }
    }

    private func choose(_ type: ReactionType?) {
        Haptics.selection()
        react(type)
    }
}

/// Les quatre réactions : applaudir, en feu, costaud, rapide.
@MainActor
enum SocialReactionSymbol {
    static func emoji(_ type: ReactionType) -> String {
        switch type {
        case .like: return "👏"
        case .fire: return "🔥"
        case .strong: return "💪"
        case .fast: return "⚡️"
        }
    }

    private static var images: [ReactionType: UIImage] = [:]

    /// L'emoji en image : un menu n'affiche pas de texte à la place d'une icône.
    static func image(_ type: ReactionType) -> UIImage {
        if let image = images[type] { return image }
        let text = emoji(type) as NSString
        let attributes: [NSAttributedString.Key: Any] = [.font: UIFont.systemFont(ofSize: 22)]
        let image = UIGraphicsImageRenderer(size: text.size(withAttributes: attributes)).image { _ in
            text.draw(at: .zero, withAttributes: attributes)
        }.withRenderingMode(.alwaysOriginal)
        images[type] = image
        return image
    }
}

/// Le tracé d'une course, dans un carré unité (nord en haut).
struct SocialRouteShape: Shape {
    let points: [SocialRoutePoint]

    func path(in rect: CGRect) -> Path {
        var path = Path()
        for (index, point) in points.enumerated() {
            let location = CGPoint(x: rect.minX + point.x * rect.width, y: rect.minY + point.y * rect.height)
            if index == 0 {
                path.move(to: location)
            } else {
                path.addLine(to: location)
            }
        }
        return path
    }
}

/// La carte du tracé : fond bleu léger, tracé bleu, départ en vert.
struct SocialRouteView: View {
    let points: [SocialRoutePoint]

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: FadioRadius.control, style: .continuous)
                .fill(Color.fadioSky.opacity(0.10))
            GeometryReader { geometry in
                let side = min(geometry.size.width, geometry.size.height) - FadioSpacing.l
                let frame = CGRect(x: (geometry.size.width - side) / 2, y: (geometry.size.height - side) / 2,
                                   width: max(side, 0), height: max(side, 0))
                ZStack(alignment: .topLeading) {
                    SocialRouteShape(points: points)
                        .path(in: frame)
                        .stroke(Color.fadioSky, style: StrokeStyle(lineWidth: 4, lineCap: .round, lineJoin: .round))
                    if let first = points.first {
                        Circle()
                            .fill(Color.fadioSuccess)
                            .frame(width: 12, height: 12)
                            .position(x: frame.minX + first.x * frame.width, y: frame.minY + first.y * frame.height)
                    }
                }
            }
        }
        .frame(height: 140)
        .accessibilityElement()
        .accessibilityLabel(Text("social.run.route"))
    }
}

/// Un QR code net (agrandi sans lissage).
enum SocialQRCode {
    /// Correction d'erreur au maximum : le logo posé au centre cache quelques cases sans gêner la lecture.
    static func image(for text: String) -> UIImage? {
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(text.utf8)
        filter.correctionLevel = "H"
        guard let output = filter.outputImage?.transformed(by: CGAffineTransform(scaleX: 12, y: 12)) else { return nil }
        guard let cgImage = CIContext().createCGImage(output, from: output.extent) else { return nil }
        return UIImage(cgImage: cgImage)
    }
}

/// Les défis qui attendent leur envoi, dans UserDefaults, par compte.
final class UserDefaultsSocialChallengeStore: SocialChallengeStoring, @unchecked Sendable {
    private let defaults: UserDefaults
    private let storageKey: String

    init(userID: String?, defaults: UserDefaults = .standard) {
        self.defaults = defaults
        storageKey = "fadioSocialChallenges:" + (userID ?? "local")
    }

    func loadData() -> Data? { defaults.data(forKey: storageKey) }

    func saveData(_ data: Data?) {
        if let data {
            defaults.set(data, forKey: storageKey)
        } else {
            defaults.removeObject(forKey: storageKey)
        }
    }
}

/// Une petite étiquette (« Sur cet iPhone »).
struct SocialTag: View {
    let title: LocalizedStringKey
    var systemImage: String = "iphone"
    var color: Color = .fadioInk2

    var body: some View {
        Label(title, systemImage: systemImage)
            .font(.caption.weight(.bold))
            .foregroundStyle(color)
            .padding(.horizontal, FadioSpacing.xs)
            .padding(.vertical, FadioSpacing.xxs)
            .background(Color.fadioSurface2, in: Capsule())
    }
}

/// Les formats propres au social (valeurs, jamais de phrases).
enum SocialFormat {
    static func kcal(_ value: Double) -> String {
        Measurement(value: value, unit: UnitEnergy.kilocalories)
            .formatted(.measurement(width: .abbreviated, usage: .asProvided, numberFormatStyle: .number.precision(.fractionLength(0))))
    }

    static func km(_ value: Double) -> String {
        Measurement(value: value, unit: UnitLength.kilometers)
            .formatted(.measurement(width: .abbreviated, usage: .asProvided, numberFormatStyle: .number.precision(.fractionLength(2))))
    }

    /// « 5′12″ ».
    static func pace(_ secondsPerKm: Double) -> String {
        let total = Int(secondsPerKm.rounded())
        let seconds = total % 60
        return "\(total / 60)′" + (seconds < 10 ? "0" : "") + "\(seconds)″"
    }

    static func duration(_ seconds: Double) -> String {
        Duration.seconds(seconds).formatted(.units(allowed: [.hours, .minutes], width: .abbreviated))
    }

    static func number(_ value: Double) -> String {
        value.formatted(.number.precision(.fractionLength(0...1)))
    }
}

/// La forme d'une publication pendant le chargement (pulse doucement, immobile si « Réduire les animations »).
struct SocialPostSkeleton: View {
    var body: some View {
        FadioCard {
            HStack(spacing: FadioSpacing.s) {
                Circle().fill(Color.fadioTrack).frame(width: 40, height: 40)
                VStack(alignment: .leading, spacing: FadioSpacing.xxs) {
                    RoundedRectangle(cornerRadius: 6, style: .continuous).fill(Color.fadioTrack).frame(width: 140, height: 12)
                    RoundedRectangle(cornerRadius: 6, style: .continuous).fill(Color.fadioTrack).frame(width: 80, height: 10)
                }
            }
            RoundedRectangle(cornerRadius: FadioRadius.control, style: .continuous)
                .fill(Color.fadioTrack)
                .frame(height: 72)
        }
        .fadioSkeleton(true)
    }
}
