import SwiftUI
import UIKit
import Photos
import FadioFeatures

// L'image de « Mes stats » : aperçu, habillage, format, chiffres à montrer, puis « Enregistrer » (Photos)
// ou « Partager » (feuille d'iOS : Instagram, messages…). Le format, le logo et l'image exportée sont ceux
// des autres partages (Surfaces/ShareImage.swift).

// MARK: Habillages

/// Les couleurs fixes d'un habillage, celles du web : elles ne suivent pas le thème de l'iPhone.
private struct RecapSharePalette {
    let top: Color
    let bottom: Color
    let text: Color
    let muted: Color
    let accent: Color
    let strong: Color
    let onAccent: Color
    let cell: Color
    let logged: Color

    init(_ theme: RecapShareTheme) {
        switch theme {
        case .signature:
            self.init(0x171233, 0x2B1A63, text: 0xFFFFFF, muted: 0.72, accent: 0x8765F8, strong: 0x29B1F2, onAccent: 0x0B0718)
        case .night:
            self.init(0x05060A, 0x141821, text: 0xF5F7FB, muted: 0.65, accent: 0x29B1F2, strong: 0x7EE0FF, onAccent: 0x03121C)
        case .light:
            self.init(0xF6F5FB, 0xE2E0EF, text: 0x171233, muted: 0.68, accent: 0x6D4DE0, strong: 0x3F2BB0, onAccent: 0xFFFFFF)
        case .flame:
            self.init(0x2A0B06, 0x6D1D0C, text: 0xFFF6EF, muted: 0.72, accent: 0xFF8A3D, strong: 0xFFD166, onAccent: 0x2A0B06)
        case .mint:
            self.init(0x04211D, 0x0B5548, text: 0xEEFDF8, muted: 0.72, accent: 0x2DD4BF, strong: 0xA7F3D0, onAccent: 0x04211D)
        case .gold:
            self.init(0x0B0A08, 0x2C2312, text: 0xFDF6E3, muted: 0.65, accent: 0xE3B341, strong: 0xFDE68A, onAccent: 0x1A1408)
        }
    }

    private init(_ top: UInt32, _ bottom: UInt32, text: UInt32, muted: Double, accent: UInt32, strong: UInt32, onAccent: UInt32) {
        let ink = Self.color(text)
        self.top = Self.color(top)
        self.bottom = Self.color(bottom)
        self.text = ink
        self.muted = ink.opacity(muted)
        self.accent = Self.color(accent)
        self.strong = Self.color(strong)
        self.onAccent = Self.color(onAccent)
        cell = ink.opacity(0.08)
        logged = ink.opacity(0.18)
    }

    private static func color(_ hex: UInt32) -> Color {
        Color(red: Double((hex >> 16) & 0xFF) / 255, green: Double((hex >> 8) & 0xFF) / 255, blue: Double(hex & 0xFF) / 255)
    }

    func fill(_ intensity: RecapIntensity) -> Color {
        switch intensity {
        case .none: return cell
        case .logged: return logged
        case .one: return accent
        case .several: return strong
        }
    }
}

private enum RecapShareText {
    static func theme(_ theme: RecapShareTheme) -> LocalizedStringKey {
        switch theme {
        case .signature: return "recap.theme.signature"
        case .night: return "recap.theme.night"
        case .light: return "recap.theme.light"
        case .flame: return "recap.theme.flame"
        case .mint: return "recap.theme.mint"
        case .gold: return "recap.theme.gold"
        }
    }

    static func eyebrow(_ kind: ShareRecapPeriod) -> LocalizedStringKey {
        switch kind {
        case .week: return "surfaces.share.card.week"
        case .month: return "surfaces.share.card.month"
        case .year: return "surfaces.share.card.year"
        }
    }

    /// Ce que VoiceOver lit de l'image.
    static func summary(_ stats: RecapStats, _ list: [RecapStat]) -> String {
        let lines = list.map { String(localized: RecapText.label($0.id)) + " " + RecapText.value($0.value) }
        return ([RecapText.title(stats.period)] + lines).joined(separator: ", ")
    }
}

// MARK: L'image

/// La carte, dessinée à 360 points de large (640 de haut en story, 360 en carré) puis rendue en 1080 pixels.
/// Tailles fixes : c'est une image, elle ne suit pas la taille du texte de l'iPhone.
struct RecapShareCardView: View {
    let stats: RecapStats
    let options: RecapShareOptions
    var username: String?

    private var isStory: Bool { options.format == .story }
    private var palette: RecapSharePalette { RecapSharePalette(options.theme) }
    private var margin: CGFloat { isStory ? 28 : 20 }
    private var width: CGFloat { CGFloat(ShareImageFormat.canvasWidth) - margin * 2 }

    private var visible: [RecapStat] {
        options.visible(from: RecapCatalog.shareable(stats), period: stats.period.kind)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            Spacer(minLength: isStory ? 14 : 8)
            switch options.layout {
            case .calendar: calendarBlock
            case .numbers: tiles(visible, columns: 2, height: numberTileHeight, valueSize: isStory ? 27 : 19)
            }
            Spacer(minLength: isStory ? 14 : 0)
            if isStory { footer }
        }
        .padding(.horizontal, margin)
        .padding(.vertical, isStory ? 40 : 20)
        .frame(width: CGFloat(ShareImageFormat.canvasWidth), height: CGFloat(options.format.canvasHeight))
        .background(LinearGradient(colors: [palette.top, palette.bottom], startPoint: .top, endPoint: .bottom))
    }

    // MARK: En-tête et pied

    private var header: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                FadioLogoMark(size: isStory ? 34 : 26, nameColor: palette.text)
                Spacer(minLength: 8)
                if !isStory { handle }
            }
            Text(RecapShareText.eyebrow(stats.period.kind))
                .font(.system(size: isStory ? 13 : 10, weight: .heavy, design: .rounded))
                .textCase(.uppercase)
                .tracking(1.4)
                .foregroundStyle(palette.strong)
                .lineLimit(1)
                .padding(.top, isStory ? 18 : 8)
            Text(verbatim: RecapText.title(stats.period))
                .font(.system(size: isStory ? 34 : 22, weight: .black, design: .rounded))
                .foregroundStyle(palette.text)
                .lineLimit(1)
                .minimumScaleFactor(0.5)
        }
    }

    @ViewBuilder
    private var handle: some View {
        if let username, !username.isEmpty {
            Text(verbatim: "@" + username)
                .font(.system(size: isStory ? 13 : 11, weight: .bold, design: .rounded))
                .foregroundStyle(palette.muted)
                .lineLimit(1)
        }
    }

    private var footer: some View {
        HStack {
            Text("recap.card.footer")
                .font(.system(size: 12, weight: .bold, design: .rounded))
                .foregroundStyle(palette.muted)
                .lineLimit(1)
            Spacer(minLength: 8)
            handle
        }
    }

    // MARK: Chiffres

    private var numberTileHeight: CGFloat {
        let rows = CGFloat(max((visible.count + 1) / 2, 1))
        let room: CGFloat = isStory ? 400 : 232
        return min((room - 8 * (rows - 1)) / rows, isStory ? 92 : 72)
    }

    private func tiles(_ list: [RecapStat], columns: Int, height: CGFloat, valueSize: CGFloat) -> some View {
        let tileWidth = (width - 8 * CGFloat(columns - 1)) / CGFloat(columns)
        let rows = stride(from: 0, to: list.count, by: columns).map { Array(list[$0..<min($0 + columns, list.count)]) }
        return VStack(alignment: .leading, spacing: 8) {
            ForEach(Array(rows.enumerated()), id: \.offset) { row in
                HStack(spacing: 8) {
                    ForEach(row.element) { stat in
                        tile(stat, valueSize: valueSize)
                            .frame(width: tileWidth, height: height)
                            .background(palette.cell, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }
                }
            }
        }
    }

    private func tile(_ stat: RecapStat, valueSize: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(RecapText.label(stat.id))
                .font(.system(size: max(valueSize * 0.46, 9), weight: .bold, design: .rounded))
                .foregroundStyle(palette.strong)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            Text(verbatim: RecapText.value(stat.value))
                .font(.system(size: valueSize, weight: .black, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(palette.text)
                .lineLimit(1)
                .minimumScaleFactor(0.45)
        }
        .padding(.horizontal, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: Calendrier

    private var statRows: Int { (visible.count + 2) / 3 }

    /// La hauteur laissée à la grille, une fois l'en-tête, les chiffres et le pied posés.
    private var gridRoom: CGFloat {
        let room: CGFloat = isStory ? 392 : 228
        let numbers = CGFloat(statRows) * ((isStory ? 54 : 46) + 8)
        return room - numbers - (isStory ? 26 : 0)
    }

    private var calendarBlock: some View {
        VStack(alignment: .leading, spacing: isStory ? 12 : 8) {
            if stats.period.kind == .year { yearGrid } else { dayGrid }
            if isStory { legend }
            if !visible.isEmpty {
                if isStory, stats.period.kind == .week {
                    // Une seule ligne de jours : les chiffres prennent la place.
                    tiles(visible, columns: 2, height: 84, valueSize: 25)
                } else {
                    tiles(visible, columns: 3, height: isStory ? 54 : 46, valueSize: isStory ? 18 : 16)
                }
            }
        }
    }

    private var dayGrid: some View {
        let weeks = stats.weeks
        let gap: CGFloat = isStory ? 5 : 4
        let side = (width - gap * 6) / 7
        let rows = CGFloat(max(weeks.count, 1))
        let height = min(side, (gridRoom - 16 - gap * rows) / rows)
        return VStack(spacing: gap) {
            HStack(spacing: gap) {
                ForEach(Array(RecapText.weekdayLetters.enumerated()), id: \.offset) { item in
                    Text(verbatim: item.element)
                        .font(.system(size: isStory ? 11 : 9, weight: .heavy, design: .rounded))
                        .foregroundStyle(palette.muted)
                        .frame(width: side, height: 14)
                }
            }
            ForEach(Array(weeks.enumerated()), id: \.offset) { week in
                HStack(spacing: gap) {
                    ForEach(Array(week.element.enumerated()), id: \.offset) { item in
                        dayCell(item.element, height: height)
                            .frame(width: side, height: height)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func dayCell(_ day: RecapDay?, height: CGFloat) -> some View {
        if let day {
            RoundedRectangle(cornerRadius: min(height * 0.28, 11), style: .continuous)
                .fill(palette.fill(day.intensity))
                .overlay {
                    Text(verbatim: String(day.day.day))
                        .font(.system(size: height * 0.4, weight: .bold, design: .rounded))
                        .foregroundStyle(day.intensity >= .one ? palette.onAccent : palette.text)
                }
        } else {
            Color.clear
        }
    }

    private var yearGrid: some View {
        let height = min((gridRoom - 3 * 11) / 12, isStory ? 20 : 16)
        return VStack(spacing: 3) {
            ForEach(stats.months) { row in
                HStack(spacing: 2) {
                    Text(verbatim: RecapText.shortMonth(row.month))
                        .font(.system(size: isStory ? 9 : 8, weight: .bold, design: .rounded))
                        .foregroundStyle(palette.muted)
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                        .frame(width: 26, alignment: .leading)
                    ForEach(Array(row.cells.enumerated()), id: \.offset) { item in
                        RoundedRectangle(cornerRadius: 2, style: .continuous)
                            .fill(item.element.map { palette.fill($0.intensity) } ?? Color.clear)
                            .frame(maxWidth: .infinity)
                    }
                }
                .frame(height: height)
            }
        }
    }

    private var legend: some View {
        HStack(spacing: 12) {
            legendItem(.one, "recap.legend.one")
            legendItem(.several, "recap.legend.several")
            legendItem(.logged, "recap.legend.logged")
        }
        .frame(height: 14)
    }

    private func legendItem(_ intensity: RecapIntensity, _ text: LocalizedStringKey) -> some View {
        HStack(spacing: 4) {
            RoundedRectangle(cornerRadius: 3, style: .continuous)
                .fill(palette.fill(intensity))
                .frame(width: 10, height: 10)
            Text(text)
                .font(.system(size: 9.5, weight: .bold, design: .rounded))
                .foregroundStyle(palette.muted)
                .lineLimit(1)
        }
    }
}

@MainActor
private enum RecapShareRenderer {
    /// L'image finale en 1080 pixels de large. Nil si le rendu échoue.
    static func render(_ card: RecapShareCardView) -> (image: UIImage, item: SharedCardImage)? {
        let renderer = ImageRenderer(content: card)
        renderer.scale = CGFloat(ShareImageFormat.renderScale)
        renderer.isOpaque = true
        guard let image = renderer.uiImage, let data = image.pngData() else { return nil }
        return (image, SharedCardImage(png: data))
    }
}

/// Ajoute une image à Photos (autorisation « ajouter seulement » : l'app ne lit pas la photothèque).
private enum RecapPhotoSaver {
    enum Outcome: Sendable {
        case saved, denied, failed
    }

    static func save(_ data: Data) async -> Outcome {
        let status = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
        guard status == .authorized || status == .limited else { return .denied }
        do {
            try await PHPhotoLibrary.shared().performChanges {
                PHAssetCreationRequest.forAsset().addResource(with: .photo, data: data, options: nil)
            }
            return .saved
        } catch {
            return .failed
        }
    }
}

// MARK: La feuille

struct RecapShareSheet: View {
    let stats: RecapStats
    private let shareable: [RecapStat]
    private let preferences: RecapSharePreferences

    @State private var options: RecapShareOptions
    @State private var openGroups: Set<RecapStatGroup> = [.training]
    @State private var previewImage: UIImage?
    @State private var rendered: SharedCardImage?
    @State private var isSaving = false
    @State private var isSaved = false
    @State private var saveProblem: SaveProblem?
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private enum SaveProblem {
        case denied, failed
    }

    private struct RenderKey: Equatable {
        var options: RecapShareOptions
        var username: String?
    }

    init(stats: RecapStats) {
        self.stats = stats
        shareable = RecapCatalog.shareable(stats)
        let preferences = RecapSharePreferences(store: SurfacesMemory.shared)
        self.preferences = preferences
        _options = State(initialValue: preferences.options)
    }

    private var card: RecapShareCardView {
        RecapShareCardView(stats: stats, options: options, username: app.profile?.username)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: FadioSpacing.l) {
                    preview
                    pickers
                    themeSection
                    statsSection
                }
                .padding(FadioSpacing.m)
            }
            .background(Color.fadioBackground.ignoresSafeArea())
            .safeAreaInset(edge: .bottom, spacing: 0) { actions }
            .navigationTitle("recap.share.title")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("action.done") { dismiss() }
                }
            }
        }
        .onChange(of: options) { _, value in
            preferences.options = value
            isSaved = false
        }
        .task(id: RenderKey(options: options, username: app.profile?.username)) { await render() }
        .alert("recap.save.problem.title", isPresented: Binding(get: { saveProblem != nil }, set: { if !$0 { saveProblem = nil } }),
               presenting: saveProblem) { problem in
            if problem == .denied {
                Button("recap.save.settings") {
                    if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                }
            }
            Button("action.ok", role: .cancel) {}
        } message: { problem in
            Text(problem == .denied ? LocalizedStringKey("recap.save.denied") : LocalizedStringKey("recap.save.failed"))
        }
    }

    private func render() async {
        rendered = nil
        // Laisse l'écran se poser avant le rendu (quelques millisecondes).
        try? await Task.sleep(for: .milliseconds(60))
        guard !Task.isCancelled else { return }
        let result = RecapShareRenderer.render(card)
        previewImage = result?.image
        rendered = result?.item
    }

    // MARK: Aperçu

    private var previewScale: CGFloat { options.format == .story ? 0.5 : 0.8 }

    private var preview: some View {
        card
            .clipShape(RoundedRectangle(cornerRadius: FadioRadius.hero, style: .continuous))
            .scaleEffect(previewScale)
            .frame(width: CGFloat(ShareImageFormat.canvasWidth) * previewScale,
                   height: CGFloat(options.format.canvasHeight) * previewScale)
            .fadioShadow(1.6)
            .frame(maxWidth: .infinity)
            .animation(reduceMotion ? nil : FadioMotion.smooth, value: options.format)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text("surfaces.share.preview.a11y \(RecapShareText.summary(stats, options.visible(from: shareable, period: stats.period.kind)))"))
            .accessibilityAddTraits(.isImage)
    }

    // MARK: Contenu, format, habillage

    private var pickers: some View {
        VStack(spacing: FadioSpacing.s) {
            Picker("recap.share.layout", selection: $options.layout) {
                Text("recap.share.layout.calendar").tag(RecapShareLayout.calendar)
                Text("recap.share.layout.numbers").tag(RecapShareLayout.numbers)
            }
            .pickerStyle(.segmented)
            Picker("surfaces.share.format", selection: $options.format) {
                Text("surfaces.share.format.story").tag(ShareImageFormat.story)
                Text("surfaces.share.format.square").tag(ShareImageFormat.square)
            }
            .pickerStyle(.segmented)
        }
    }

    private var themeSection: some View {
        VStack(alignment: .leading, spacing: FadioSpacing.xs) {
            Text("recap.share.theme")
                .font(.subheadline.weight(.bold))
                .foregroundStyle(Color.fadioInk)
                .accessibilityAddTraits(.isHeader)
            HStack(spacing: FadioSpacing.xxs) {
                ForEach(RecapShareTheme.allCases, id: \.self) { theme in
                    themeButton(theme)
                }
            }
        }
    }

    private func themeButton(_ theme: RecapShareTheme) -> some View {
        let palette = RecapSharePalette(theme)
        let isSelected = options.theme == theme
        return Button {
            Haptics.selection()
            options.theme = theme
        } label: {
            // Deux aplats : le fond et l'accent de l'image.
            Circle()
                .fill(palette.bottom)
                .overlay { Circle().fill(palette.accent).padding(9) }
                .overlay { Circle().strokeBorder(Color.fadioLine, lineWidth: 1) }
                .padding(4)
                .overlay {
                    if isSelected { Circle().strokeBorder(Color.fadioVioletText, lineWidth: 2.5) }
                }
                .overlay {
                    if isSelected {
                        Image(systemName: "checkmark")
                            .font(.system(size: 13, weight: .black))
                            .foregroundStyle(palette.onAccent)
                    }
                }
                .frame(width: 44, height: 44)
                .frame(maxWidth: .infinity)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(RecapShareText.theme(theme)))
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    // MARK: Chiffres à montrer

    private var statsSection: some View {
        let chosen = options.chosen(from: shareable)
        let capacity = options.capacity(for: stats.period.kind)
        return VStack(alignment: .leading, spacing: FadioSpacing.s) {
            FadioSectionHeader("recap.share.stats") {
                Text(verbatim: "\(chosen.count) / \(RecapShareOptions.maximum)")
                    .monospacedDigit()
                    .foregroundStyle(Color.fadioInk2)
            }
            if chosen.count > capacity {
                hint(Text("recap.share.capacity \(capacity)"))
            }
            ForEach(RecapStatGroup.allCases, id: \.self) { group in
                let list = shareable.filter { $0.id.group == group }
                if !list.isEmpty { groupCard(group, list) }
            }
            hint(Text("recap.share.privacy"))
        }
    }

    private func hint(_ text: Text) -> some View {
        text
            .font(.footnote)
            .foregroundStyle(Color.fadioInk2)
    }

    private func groupCard(_ group: RecapStatGroup, _ list: [RecapStat]) -> some View {
        FadioCard {
            DisclosureGroup(isExpanded: isOpen(group)) {
                VStack(spacing: 0) {
                    ForEach(list) { stat in
                        statRow(stat)
                    }
                }
                .padding(.top, FadioSpacing.xs)
            } label: {
                Text(RecapText.group(group))
                    .font(.headline)
                    .foregroundStyle(Color.fadioInk)
                    .frame(minHeight: 44)
            }
            .tint(Color.fadioVioletText)
        }
    }

    private func isOpen(_ group: RecapStatGroup) -> Binding<Bool> {
        Binding(get: { openGroups.contains(group) }, set: { open in
            if open {
                _ = openGroups.insert(group)
            } else {
                _ = openGroups.remove(group)
            }
        })
    }

    private static func symbol(isOn: Bool) -> String {
        let icon = (on: "checkmark.circle.fill", off: "circle")
        return isOn ? icon.on : icon.off
    }

    private func statRow(_ stat: RecapStat) -> some View {
        let isOn = options.selection.contains(stat.id)
        return Button {
            Haptics.selection()
            options.toggle(stat.id, in: shareable)
        } label: {
            HStack(spacing: FadioSpacing.s) {
                Image(systemName: Self.symbol(isOn: isOn))
                    .font(.title3)
                    .foregroundStyle(isOn ? Color.fadioViolet : Color.fadioInk3)
                Text(RecapText.label(stat.id))
                    .font(.subheadline)
                    .foregroundStyle(Color.fadioInk)
                    .multilineTextAlignment(.leading)
                Spacer(minLength: FadioSpacing.xs)
                Text(verbatim: RecapText.value(stat.value))
                    .font(.subheadline.weight(.bold))
                    .monospacedDigit()
                    .foregroundStyle(Color.fadioInk2)
                    .multilineTextAlignment(.trailing)
            }
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!isOn && !options.canAdd(to: shareable))
        .opacity(isOn || options.canAdd(to: shareable) ? 1 : 0.45)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }

    // MARK: Enregistrer, partager

    private var actions: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: FadioSpacing.s) {
                saveButton
                shareButton
            }
            VStack(spacing: FadioSpacing.xs) {
                shareButton
                saveButton
            }
        }
        .padding(.horizontal, FadioSpacing.m)
        .padding(.vertical, FadioSpacing.s)
        .frame(maxWidth: .infinity)
        .background(Color.fadioBackground.ignoresSafeArea())
        .overlay(alignment: .top) { Divider().overlay(Color.fadioLine) }
        // Au-delà, les deux boutons couvriraient l'aperçu sur un petit iPhone.
        .dynamicTypeSize(...DynamicTypeSize.accessibility2)
    }

    private var saveButton: some View {
        Button {
            Task { await save() }
        } label: {
            Label(isSaved ? LocalizedStringKey("recap.save.done") : LocalizedStringKey("recap.save.action"), systemImage: saveSymbol)
                .lineLimit(1)
        }
        .buttonStyle(.fadioSecondary)
        .disabled(rendered == nil || isSaving || isSaved)
    }

    private var saveSymbol: String { isSaved ? "checkmark" : "photo.badge.plus" }

    @ViewBuilder
    private var shareButton: some View {
        if let rendered, let previewImage {
            ShareLink(item: rendered, preview: SharePreview(Text(verbatim: RecapText.title(stats.period)), image: Image(uiImage: previewImage))) {
                Label("recap.share.send", systemImage: "square.and.arrow.up")
                    .lineLimit(1)
            }
            .buttonStyle(.fadioPrimary)
        } else {
            Button {} label: {
                Label("recap.share.send", systemImage: "square.and.arrow.up")
                    .lineLimit(1)
            }
            .buttonStyle(.fadioPrimary)
            .disabled(true)
        }
    }

    private func save() async {
        guard let data = rendered?.png else { return }
        isSaving = true
        defer { isSaving = false }
        let current = options
        switch await RecapPhotoSaver.save(data) {
        case .saved:
            // L'habillage a pu changer pendant l'enregistrement : cette image-là n'est pas encore dans Photos.
            isSaved = current == options
            Haptics.success()
            AccessibilityNotification.Announcement(String(localized: "recap.save.done")).post()
        case .denied:
            saveProblem = .denied
        case .failed:
            saveProblem = .failed
        }
    }
}
