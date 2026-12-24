import SwiftUI
import UIKit
import CoreTransferable
import UniformTypeIdentifiers
import FadioFeatures

// Les images partagées (séance, record, récap) : la carte aux couleurs de la DA, logo FADIO en haut à gauche,
// rendue en PNG (`ImageRenderer`) et partagée par la feuille d'iOS (`ShareLink`).
// Réutilisable par les autres domaines : `ShareImageComposer` (dans une feuille existante) ou `ShareCardSheet`.

/// Les teintes fixes de la carte : une image partagée ne suit pas le thème de l'iPhone.
enum ShareCardPalette {
    static let violet = Color(red: 0x7C / 255, green: 0x5C / 255, blue: 0xFC / 255)
    static let mid = Color(red: 0xA0 / 255, green: 0x5C / 255, blue: 0xF0 / 255)
    static let coral = Color(red: 0xFF / 255, green: 0x6F / 255, blue: 0x61 / 255)
    static let lavender = Color(red: 0xF6 / 255, green: 0xF5 / 255, blue: 0xFB / 255)
    static let ink = Color(red: 0x17 / 255, green: 0x16 / 255, blue: 0x2B / 255)
    static let ink2 = Color(red: 0x5C / 255, green: 0x5A / 255, blue: 0x73 / 255)
    static let violetText = Color(red: 0x5B / 255, green: 0x3F / 255, blue: 0xD9 / 255)

    static var gradient: LinearGradient {
        LinearGradient(colors: [violet, mid, coral], startPoint: .topLeading, endPoint: .bottomTrailing)
    }
}

/// Le logo FADIO en 3D (celui de l'icône de l'app) sur sa tuile blanche : lisible sur le dégradé, le clair et une photo.
/// L'ancien logo en aplat ne doit plus servir nulle part : `mascot-icon` est la seule image du logo.
struct FadioLogoMark: View {
    var size: CGFloat = 34
    var showsName = true
    var nameColor: Color = .white

    var body: some View {
        HStack(spacing: size * 0.28) {
            Image(MascotPose.icon.imageName)
                .resizable()
                .interpolation(.high)
                .scaledToFit()
                .padding(size * 0.08)
                .frame(width: size, height: size)
                .background(Color.white, in: RoundedRectangle(cornerRadius: size * 0.3, style: .continuous))
            if showsName {
                Text("surfaces.brand")
                    .font(.system(size: size * 0.46, weight: .black, design: .rounded))
                    .tracking(size * 0.08)
                    .foregroundStyle(nameColor)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("surfaces.brand"))
    }
}

/// La carte, dessinée à sa taille de rendu (360 pt de large ; 640 en story, 360 en carré).
struct ShareCardView: View {
    let content: ShareCardContent
    let format: ShareImageFormat
    let style: ShareImageStyle
    /// « @camille », si le profil a un pseudo.
    var username: String?

    private var isStory: Bool { format == .story }
    private var primary: Color { style.usesLightText ? .white : ShareCardPalette.ink }
    private var secondary: Color { style.usesLightText ? Color.white.opacity(0.85) : ShareCardPalette.ink2 }
    private var accent: Color { style.usesLightText ? .white : ShareCardPalette.violetText }

    var body: some View {
        ZStack(alignment: .bottomTrailing) {
            background
            MascotView(pose: mascotPose, size: isStory ? 190 : 124)
                .offset(x: 16, y: 8)
            VStack(alignment: .leading, spacing: 0) {
                FadioLogoMark(size: isStory ? 36 : 30, nameColor: primary)
                Text(kindKey)
                    .font(.system(size: isStory ? 14 : 12, weight: .heavy, design: .rounded))
                    .textCase(.uppercase)
                    .tracking(1.6)
                    .foregroundStyle(secondary)
                    .padding(.top, isStory ? 44 : 18)
                title
                    .font(.system(size: isStory ? 42 : 28, weight: .black, design: .rounded))
                    .foregroundStyle(primary)
                    .lineLimit(2)
                    .minimumScaleFactor(0.6)
                    .padding(.top, 4)
                if let date = dateText {
                    Text(verbatim: date)
                        .font(.system(size: isStory ? 16 : 13, weight: .bold, design: .rounded))
                        .foregroundStyle(secondary)
                        .padding(.top, 2)
                }
                if isStory {
                    VStack(alignment: .leading, spacing: 20) { statViews }
                        .padding(.top, 36)
                    Spacer(minLength: 0)
                } else {
                    Spacer(minLength: 0)
                    HStack(alignment: .top, spacing: 14) { statViews }
                        .padding(.trailing, 96)
                }
                if let username, !username.isEmpty {
                    Text(verbatim: "@" + username)
                        .font(.system(size: isStory ? 14 : 12, weight: .heavy, design: .rounded))
                        .foregroundStyle(secondary)
                        .padding(.top, isStory ? 0 : 10)
                }
            }
            .padding(isStory ? 28 : 22)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .shadow(color: style == .sticker ? Color.black.opacity(0.45) : .clear, radius: 6, y: 1)
        }
        .frame(width: CGFloat(ShareImageFormat.canvasWidth), height: CGFloat(format.canvasHeight))
        .clipShape(RoundedRectangle(cornerRadius: style.isTransparent ? 0 : FadioRadius.hero, style: .continuous))
        .environment(\.colorScheme, style == .light ? .light : .dark)
    }

    @ViewBuilder
    private var background: some View {
        switch style {
        case .gradient: ShareCardPalette.gradient
        case .light: ShareCardPalette.lavender
        case .sticker: Color.clear
        }
    }

    @ViewBuilder
    private var statViews: some View {
        ForEach(content.stats(for: format)) { stat in
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: ShareCardText.value(stat))
                    .font(.system(size: isStory ? 34 : 22, weight: .black, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(stat.kind == .recordSet || stat.kind == .recordOneRep ? accent : primary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                Text(ShareCardText.labelKey(stat.kind))
                    .font(.system(size: isStory ? 14 : 11, weight: .bold, design: .rounded))
                    .foregroundStyle(secondary)
                    .lineLimit(1)
                if stat.kind == .recordSet || stat.kind == .recordOneRep, content.kind == .workout, let highlight = content.highlight {
                    Text(verbatim: highlight)
                        .font(.system(size: isStory ? 13 : 10, weight: .semibold, design: .rounded))
                        .foregroundStyle(secondary)
                        .lineLimit(1)
                }
            }
        }
    }

    private var title: Text {
        if let name = content.title, !name.isEmpty { return Text(verbatim: name) }
        return Text(kindKey)
    }

    private var kindKey: LocalizedStringKey { ShareCardText.kindKey(content) }

    private var dateText: String? {
        guard let day = content.day,
              let date = Calendar.current.date(from: DateComponents(year: day.year, month: day.month, day: day.day))
        else { return nil }
        return date.formatted(.dateTime.weekday(.wide).day().month(.wide))
    }

    private var mascotPose: MascotPose {
        MascotPose(rawValue: content.mascot.rawValue) ?? .celebrate
    }
}

/// Textes de la carte : clés de traduction et valeurs formatées.
enum ShareCardText {
    static func kindKey(_ content: ShareCardContent) -> LocalizedStringKey {
        switch content.kind {
        case .workout: return "surfaces.share.card.workout"
        case .record: return "surfaces.share.card.record"
        case .recap:
            switch content.period ?? .week {
            case .week: return "surfaces.share.card.week"
            case .month: return "surfaces.share.card.month"
            case .year: return "surfaces.share.card.year"
            }
        }
    }

    static func labelKey(_ kind: ShareStat.Kind) -> LocalizedStringKey {
        switch kind {
        case .duration: return "surfaces.share.stat.duration"
        case .volume: return "surfaces.share.stat.volume"
        case .sets: return "surfaces.share.stat.sets"
        case .exercises: return "surfaces.share.stat.exercises"
        case .recordSet: return "surfaces.share.stat.recordSet"
        case .recordOneRep: return "surfaces.share.stat.recordOneRep"
        case .sessions: return "surfaces.share.stat.sessions"
        case .records: return "surfaces.share.stat.records"
        case .weightChange: return "surfaces.share.stat.weightChange"
        case .activeKcal: return "surfaces.share.stat.activeKcal"
        }
    }

    static func value(_ stat: ShareStat) -> String {
        switch stat.kind {
        case .duration:
            return Duration.seconds(stat.value).formatted(.units(allowed: [.hours, .minutes], width: .abbreviated))
        case .volume:
            if stat.value >= 10_000 {
                return Measurement(value: stat.value / 1000, unit: UnitMass.metricTons)
                    .formatted(.measurement(width: .abbreviated, usage: .asProvided,
                                            numberFormatStyle: .number.precision(.fractionLength(0...1))))
            }
            return Format.kg(stat.value)
        case .recordSet:
            let reps = Int((stat.secondary ?? 0).rounded())
            return String(localized: "surfaces.share.value.set \(Format.kg(stat.value)) \(reps)")
        case .recordOneRep:
            return Format.kg(stat.value)
        case .weightChange:
            let sign = stat.value > 0 ? "+" : (stat.value < 0 ? "−" : "")
            return sign + Format.kg(abs(stat.value))
        case .sets, .exercises, .sessions, .records, .activeKcal:
            return Format.whole(stat.value)
        }
    }

    /// Ce que VoiceOver lit de la carte.
    static func summary(_ content: ShareCardContent, format: ShareImageFormat) -> String {
        var parts: [String] = []
        if let title = content.title, !title.isEmpty { parts.append(title) }
        for stat in content.stats(for: format) {
            parts.append(value(stat) + " " + String(localized: labelResource(stat.kind)))
        }
        return parts.joined(separator: ", ")
    }

    private static func labelResource(_ kind: ShareStat.Kind) -> String.LocalizationValue {
        switch kind {
        case .duration: return "surfaces.share.stat.duration"
        case .volume: return "surfaces.share.stat.volume"
        case .sets: return "surfaces.share.stat.sets"
        case .exercises: return "surfaces.share.stat.exercises"
        case .recordSet: return "surfaces.share.stat.recordSet"
        case .recordOneRep: return "surfaces.share.stat.recordOneRep"
        case .sessions: return "surfaces.share.stat.sessions"
        case .records: return "surfaces.share.stat.records"
        case .weightChange: return "surfaces.share.stat.weightChange"
        case .activeKcal: return "surfaces.share.stat.activeKcal"
        }
    }
}

/// L'image prête à partager (PNG : la transparence du sticker est gardée).
struct SharedCardImage: Transferable, Sendable {
    let png: Data

    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(exportedContentType: .png) { item in item.png }
    }
}

@MainActor
enum ShareCardRenderer {
    /// Rend la carte en 1080 px de large. Nil si le rendu échoue.
    static func render(_ content: ShareCardContent, format: ShareImageFormat, style: ShareImageStyle,
                       username: String?) -> (image: UIImage, item: SharedCardImage)? {
        let renderer = ImageRenderer(content: ShareCardView(content: content, format: format, style: style, username: username))
        renderer.scale = CGFloat(ShareImageFormat.renderScale)
        renderer.isOpaque = !style.isTransparent
        guard let image = renderer.uiImage, let data = image.pngData() else { return nil }
        return (image, SharedCardImage(png: data))
    }
}

/// Aperçu, choix du format et du style, puis bouton « Partager l'image » (feuille de partage d'iOS).
struct ShareImageComposer: View {
    let content: ShareCardContent
    @Binding var format: ShareImageFormat
    @Binding var style: ShareImageStyle
    var username: String?

    @State private var rendered: SharedCardImage?
    @State private var previewImage: UIImage?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: FadioSpacing.m) {
            preview
            ViewThatFits(in: .horizontal) {
                HStack(spacing: FadioSpacing.s) { pickers }
                VStack(spacing: FadioSpacing.s) { pickers }
            }
            if style == .sticker {
                Text("surfaces.share.sticker.hint")
                    .font(.footnote)
                    .foregroundStyle(.fadioInk2)
                    .multilineTextAlignment(.center)
            }
            shareButton
        }
        .task(id: renderKey) {
            rendered = nil
            // Laisse l'écran se poser avant le rendu (quelques millisecondes, pas de saut visible).
            try? await Task.sleep(for: .milliseconds(60))
            guard !Task.isCancelled else { return }
            let result = ShareCardRenderer.render(content, format: format, style: style, username: username)
            previewImage = result?.image
            rendered = result?.item
        }
    }

    private var renderKey: String {
        [format.rawValue, style.rawValue, ShareCardText.summary(content, format: format), username ?? ""].joined(separator: "|")
    }

    private var preview: some View {
        ShareCardView(content: content, format: format, style: style, username: username)
            .background {
                if style.isTransparent { StickerCheckerboard() }
            }
            .clipShape(RoundedRectangle(cornerRadius: FadioRadius.hero, style: .continuous))
            .scaleEffect(previewScale)
            .frame(width: CGFloat(ShareImageFormat.canvasWidth) * previewScale, height: CGFloat(format.canvasHeight) * previewScale)
            .fadioShadow(1.6)
            .frame(maxWidth: .infinity)
            .animation(reduceMotion ? nil : FadioMotion.smooth, value: format)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text("surfaces.share.preview.a11y \(ShareCardText.summary(content, format: format))"))
            .accessibilityAddTraits(.isImage)
    }

    /// L'aperçu tient dans l'écran : la story est réduite plus que le carré.
    private var previewScale: CGFloat { format == .story ? 0.6 : 0.8 }

    @ViewBuilder
    private var pickers: some View {
        Picker("surfaces.share.format", selection: $format) {
            Text("surfaces.share.format.story").tag(ShareImageFormat.story)
            Text("surfaces.share.format.square").tag(ShareImageFormat.square)
        }
        .pickerStyle(.segmented)
        Picker("surfaces.share.style", selection: $style) {
            Text("surfaces.share.style.gradient").tag(ShareImageStyle.gradient)
            Text("surfaces.share.style.light").tag(ShareImageStyle.light)
            Text("surfaces.share.style.sticker").tag(ShareImageStyle.sticker)
        }
        .pickerStyle(.segmented)
    }

    @ViewBuilder
    private var shareButton: some View {
        if let rendered, let previewImage {
            ShareLink(item: rendered, preview: SharePreview(Text(ShareCardText.kindKey(content)), image: Image(uiImage: previewImage))) {
                Label("surfaces.share.image.action", systemImage: "square.and.arrow.up")
            }
            .buttonStyle(.fadioPrimary)
        } else {
            Button {} label: {
                Label("surfaces.share.image.preparing", systemImage: "hourglass")
            }
            .buttonStyle(.fadioPrimary)
            .disabled(true)
        }
    }
}

/// Le damier qui montre la transparence du sticker dans l'aperçu (pas dans l'image).
private struct StickerCheckerboard: View {
    var body: some View {
        Canvas { context, size in
            let cell: CGFloat = 16
            let columns = Int(ceil(size.width / cell))
            let rows = Int(ceil(size.height / cell))
            context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(Color(red: 0.29, green: 0.28, blue: 0.38)))
            for row in 0..<rows {
                for column in 0..<columns where (row + column) % 2 == 0 {
                    let rect = CGRect(x: CGFloat(column) * cell, y: CGFloat(row) * cell, width: cell, height: cell)
                    context.fill(Path(rect), with: .color(Color(red: 0.37, green: 0.36, blue: 0.45)))
                }
            }
        }
        .accessibilityHidden(true)
    }
}

/// Une feuille complète de partage en image, pour les autres domaines (record, récap) :
/// `ShareCardSheet(content: .record(record))` ou `.recap(...)`.
struct ShareCardSheet: View {
    let content: ShareCardContent
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var format: ShareImageFormat
    @State private var style: ShareImageStyle
    private let preferences: ShareImagePreferences

    init(content: ShareCardContent) {
        self.content = content
        let preferences = ShareImagePreferences(store: SurfacesMemory.shared)
        self.preferences = preferences
        _format = State(initialValue: preferences.format)
        _style = State(initialValue: preferences.style)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                ShareImageComposer(content: content, format: $format, style: $style, username: app.profile?.username)
                    .padding(FadioSpacing.m)
            }
            .background(Color.fadioBackground)
            .navigationTitle(Text("surfaces.share.title"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("action.done") { dismiss() }
                }
            }
        }
        .onChange(of: format) { _, value in preferences.format = value }
        .onChange(of: style) { _, value in preferences.style = value }
    }
}
