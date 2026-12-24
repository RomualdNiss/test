import AppIntents
import SwiftUI
import WidgetKit
import FadioFeatures

/// Une entrée de la frise des widgets : ce qu'il faut montrer à cette heure ; nil : pas connecté.
struct SnapshotEntry: TimelineEntry {
    let date: Date
    let snapshot: WidgetSnapshot?

    /// Exemple pour la galerie de widgets et les aperçus.
    static var sample: SnapshotEntry {
        var snapshot = WidgetSnapshot(day: DayKey(date: .now, timeZone: .current), timeZoneID: TimeZone.current.identifier,
                                      generatedAt: .now, nextAction: .drinkWater)
        snapshot.kcalIn = 1850
        snapshot.kcalGoal = 2380
        snapshot.kcalRemaining = 530
        snapshot.kcalStatus = "under"
        snapshot.waterLiters = 1.75
        snapshot.waterGoalLiters = 2.5
        snapshot.waterRemainingLiters = 0.75
        snapshot.steps = 7400
        snapshot.stepsGoal = 9000
        snapshot.proteinGrams = 120
        snapshot.proteinGoalGrams = 165
        snapshot.carbsGrams = 190
        snapshot.carbsGoalGrams = 260
        snapshot.fatGrams = 52
        snapshot.fatGoalGrams = 75
        return SnapshotEntry(date: .now, snapshot: snapshot)
    }
}

/// Lit l'instantané dans le groupe d'apps et prévoit la nouvelle journée à minuit (fuseau du profil).
struct SnapshotProvider: TimelineProvider {
    func placeholder(in context: Context) -> SnapshotEntry { .sample }

    func getSnapshot(in context: Context, completion: @escaping (SnapshotEntry) -> Void) {
        completion(context.isPreview ? .sample : Self.entry(at: .now))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<SnapshotEntry>) -> Void) {
        let now = Date()
        let entry = Self.entry(at: now)
        var entries = [entry]
        if let snapshot = entry.snapshot {
            entries += snapshot.changes(after: now).map { SnapshotEntry(date: $0, snapshot: snapshot.displayed(at: $0)) }
        }
        // L'app recharge les widgets après chaque écriture ; ceci n'est qu'un filet de sécurité.
        completion(Timeline(entries: entries, policy: .after(now.addingTimeInterval(30 * 60))))
    }

    static func entry(at date: Date) -> SnapshotEntry {
        guard let directory = FadioShared.containerURL,
              let snapshot = WidgetSnapshotStore(directory: directory).load() else {
            return SnapshotEntry(date: date, snapshot: nil)
        }
        return SnapshotEntry(date: date, snapshot: snapshot.displayed(at: date))
    }
}

/// La palette de la DA (docs/redesign/03-direction-artistique.md), recopiée ici : l'extension n'embarque pas
/// le catalogue de couleurs de l'app. « …Fill » remplit (anneaux, barres) ; sans suffixe, la teinte se lit en texte.
enum WidgetPalette {
    static let violet = dynamic(light: 0x7C5CFC, dark: 0x9A80FF)
    static let violetText = dynamic(light: 0x5B3FD9, dark: 0xB9A8FF)
    static let coralFill = dynamic(light: 0xFF6F61, dark: 0xFF8A7E)
    static let coral = dynamic(light: 0xBF3F35, dark: 0xFF9F95)
    static let skyFill = dynamic(light: 0x2BA4F7, dark: 0x5BBBFA)
    static let sky = dynamic(light: 0x0B6BAE, dark: 0x7FCCFF)
    static let amberFill = dynamic(light: 0xFFB547, dark: 0xFFC56E)
    static let successFill = dynamic(light: 0x1FB57A, dark: 0x3FD19E)
    static let success = dynamic(light: 0x0B7650, dark: 0x55DBA9)
    static let background = dynamic(light: 0xF6F5FB, dark: 0x12121C)
    static let surface = dynamic(light: 0xFFFFFF, dark: 0x1C1C2B)
    static let ink = dynamic(light: 0x17162B, dark: 0xF4F3FA)
    static let ink2 = dynamic(light: 0x5C5A73, dark: 0xADABC3)
    /// Les boutons d'eau, posés sur le verre qui se remplit : opaques, pour rester lisibles à tous les niveaux.
    static let waterButton = dynamic(light: 0xDDF0FE, dark: 0x24384F)
    /// Tapé : le bleu du texte en clair, un bleu soutenu en sombre ; la coche blanche s'y lit.
    static let waterDone = dynamic(light: 0x0B6BAE, dark: 0x1C7FC4)
    /// Les boutons du widget Repas rapide, et leur état tapé (la coche blanche s'y lit).
    static let foodButton = dynamic(light: 0xF1EDFF, dark: 0x2B2745)
    static let foodDone = dynamic(light: 0x7C5CFC, dark: 0x7C5CFC)
    static let track = Color(UIColor { traits in
        traits.userInterfaceStyle == .dark ? UIColor(white: 1, alpha: 0.12) : UIColor(red: 23 / 255, green: 22 / 255, blue: 43 / 255, alpha: 0.08)
    })

    static let neutral = Color(UIColor { traits in
        traits.userInterfaceStyle == .dark ? UIColor(white: 1, alpha: 0.15) : UIColor(red: 124 / 255, green: 92 / 255, blue: 252 / 255, alpha: 0.14)
    })

    /// Anciens noms, gardés pour le code qui les lit encore.
    static var accent: Color { violet }

    private static func dynamic(light: UInt32, dark: UInt32) -> Color {
        Color(UIColor { traits in
            color(traits.userInterfaceStyle == .dark ? dark : light)
        })
    }

    private static func color(_ hex: UInt32) -> UIColor {
        UIColor(red: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
                blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
    }
}

/// Le thème des widgets, choisi dans Réglages › Apparence : clair, sombre, ou comme l'iPhone.
enum WidgetTheme {
    static var preference: AppearancePreference {
        AppearancePreference(widgetStored: FadioShared.defaults?.string(forKey: AppearancePreference.widgetStorageKey))
    }

    /// Nil : celui de l'iPhone.
    static func forced(_ preference: AppearancePreference) -> ColorScheme? {
        switch preference {
        case .light: return .light
        case .dark: return .dark
        case .system: return nil
        }
    }

    /// Une couleur de la palette, figée dans le thème choisi. Pour les teintes qu'iOS applique lui-même
    /// (fond d'une activité en direct) : elles ignorent l'environnement des vues.
    static func color(_ color: Color, for preference: AppearancePreference = WidgetTheme.preference) -> Color {
        guard let scheme = forced(preference) else { return color }
        let traits = UITraitCollection(userInterfaceStyle: scheme == .dark ? .dark : .light)
        return Color(uiColor: UIColor(color).resolvedColor(with: traits))
    }
}

/// Applique le thème choisi. Pas sur l'écran verrouillé en transparence ni sur un écran d'accueil teinté :
/// là, iOS impose ses couleurs.
private struct WidgetThemeModifier: ViewModifier {
    @Environment(\.colorScheme) private var system
    @Environment(\.widgetRenderingMode) private var renderingMode

    func body(content: Content) -> some View {
        let forced = renderingMode == .fullColor ? WidgetTheme.forced(WidgetTheme.preference) : nil
        content.environment(\.colorScheme, forced ?? system)
    }
}

extension View {
    func widgetTheme() -> some View { modifier(WidgetThemeModifier()) }

    /// Le contenu et le fond d'un widget, dans le même thème.
    func themedWidget() -> some View { themedWidget { WidgetPalette.surface } }

    func themedWidget<Background: View>(@ViewBuilder background: () -> Background) -> some View {
        let fill = background().widgetTheme()
        return widgetTheme().containerBackground(for: .widget) { fill }
    }
}

/// Les mouvements des widgets. iOS anime le passage d'un état au suivant ; on n'en règle que le rythme.
enum WidgetMotion {
    static let fill = Animation.smooth(duration: 0.7)
}

extension View {
    /// Un nombre qui défile vers sa nouvelle valeur au lieu de sauter.
    func rollingNumber(_ value: Double) -> some View {
        contentTransition(.numericText(value: value))
            .animation(WidgetMotion.fill, value: value)
    }
}

/// Un bouton d'eau. C'est un `Toggle` et non un `Button` : iOS montre son état « coché » à l'instant du tap,
/// avant même d'avoir réveillé l'app ; le widget redessiné revient ensuite à l'état normal.
struct WaterTap<Content: View>: View {
    let milliliters: Int
    @ViewBuilder let content: () -> Content

    var body: some View {
        Toggle(isOn: false, intent: SurfaceAddWaterIntent(milliliters: milliliters)) {
            content()
        }
        .toggleStyle(InstantTapStyle(ink: WidgetPalette.sky, fill: WidgetPalette.waterButton, done: WidgetPalette.waterDone))
        .widgetAccentable()
        .accessibilityLabel(Text("surfaces.widget.water.addVessel \(milliliters)"))
        .accessibilityRemoveTraits(.isToggle)
        .accessibilityAddTraits(.isButton)
    }
}

/// Le fond d'un bouton ou d'une carte de widget. En écran d'accueil teinté ou transparent, iOS ne garde que
/// l'opacité : un fond plein y cacherait le texte.
private struct WidgetTile: ViewModifier {
    let fill: Color
    @Environment(\.widgetRenderingMode) private var renderingMode

    func body(content: Content) -> some View {
        content.background(renderingMode == .fullColor ? fill : Color.primary.opacity(0.15),
                           in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}

extension View {
    func widgetTile(_ fill: Color) -> some View { modifier(WidgetTile(fill: fill)) }
}

/// Un bouton de widget qui montre sa coche à l'instant du tap (voir `WaterTap`).
struct InstantTapStyle: ToggleStyle {
    let ink: Color
    let fill: Color
    let done: Color

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(configuration.isOn ? 0 : 1)
            .overlay {
                Image(systemName: "checkmark")
                    .font(.subheadline.weight(.black))
                    .foregroundStyle(Color.white)
                    .scaleEffect(configuration.isOn ? 1 : 0.4)
                    .opacity(configuration.isOn ? 1 : 0)
            }
            .foregroundStyle(ink)
            .widgetTile(configuration.isOn ? done : fill)
            .contentShape(Rectangle())
            .animation(.snappy(duration: 0.25), value: configuration.isOn)
    }
}

/// Surtitre de widget : pastille d'icône et libellé en capitales espacées (token `caption` de la DA).
struct WidgetHeader: View {
    let titleKey: LocalizedStringKey
    let systemImage: String
    let color: Color

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: systemImage)
                .font(.caption2.weight(.bold))
                .widgetAccentable()
            Text(titleKey)
                .font(.caption2.weight(.heavy))
                .textCase(.uppercase)
                .tracking(0.6)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .foregroundStyle(color)
        .accessibilityHidden(true)
    }
}

/// Anneau de progression : la piste garde sa silhouette en rendu teinté (iOS 26), la valeur est accentuable.
struct WidgetRing: View {
    let fraction: Double
    let color: Color
    var lineWidth: CGFloat = 6

    var body: some View {
        ZStack {
            Circle().stroke(WidgetPalette.track, lineWidth: lineWidth)
            Circle()
                .trim(from: 0, to: min(max(fraction, 0), 1))
                .stroke(color, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .widgetAccentable()
                .animation(WidgetMotion.fill, value: fraction)
        }
        .padding(lineWidth / 2)
        .accessibilityHidden(true)
    }
}

/// Barre de progression horizontale (pas, protéines, eau).
struct WidgetBar: View {
    let fraction: Double
    let color: Color
    var height: CGFloat = 6

    var body: some View {
        GeometryReader { geometry in
            ZStack(alignment: .leading) {
                Capsule().fill(WidgetPalette.track)
                Capsule()
                    .fill(color)
                    .frame(width: max(height, geometry.size.width * min(max(fraction, 0), 1)))
                    .opacity(fraction > 0 ? 1 : 0)
                    .widgetAccentable()
                    .animation(WidgetMotion.fill, value: fraction)
            }
        }
        .frame(height: height)
        .accessibilityHidden(true)
    }
}

/// La mascotte d'un widget (catalogue `WidgetAssets`), montrée seulement en couleurs réelles :
/// en rendu teinté ou transparent, une illustration 3D devient une tache. `symbol` prend alors sa place.
struct WidgetMascotImage: View {
    let mascot: WidgetMascot
    var size: CGFloat = 40
    var symbol: String?
    @Environment(\.widgetRenderingMode) private var renderingMode

    var body: some View {
        if renderingMode == .fullColor {
            Image(mascotImageName)
                .resizable()
                .scaledToFit()
                .frame(width: size, height: size)
                .accessibilityHidden(true)
        } else if let symbol {
            Image(systemName: symbol)
                .font(.system(size: size * 0.5, weight: .bold))
                .frame(width: size, height: size)
                .widgetAccentable()
                .accessibilityHidden(true)
        }
    }

    private var mascotImageName: String { "widget-mascot-" + mascot.rawValue }
}

/// Le bouton « +250 ml » (intent exécuté dans l'app, fonctionne hors ligne).
struct AddWaterButton: View {
    var expands = false
    var height: CGFloat = 32

    var body: some View {
        WaterTap(milliliters: 250) {
            Label("surfaces.widget.addWater", systemImage: "drop.fill")
                .font(.caption.weight(.heavy))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .padding(.horizontal, 10)
                .frame(maxWidth: expands ? .infinity : nil, minHeight: height)
        }
    }
}

/// Formats des widgets (l'extension n'a pas les aides de l'app).
enum WidgetFormat {
    static func liters(_ value: Double) -> String {
        Measurement(value: value, unit: UnitVolume.liters)
            .formatted(.measurement(width: .abbreviated, usage: .asProvided,
                                    numberFormatStyle: .number.precision(.fractionLength(0...2))))
    }

    /// « 1,75 », sans unité (devant « / 2,5 l »).
    static func decimal(_ value: Double) -> String { value.formatted(.number.precision(.fractionLength(0...2))) }

    /// « 23:10 », « 1:02:10 ».
    static func clock(_ seconds: TimeInterval) -> String {
        let total = max(0, Int(seconds.rounded()))
        let h = total / 3600, m = (total % 3600) / 60, s = total % 60
        return h > 0 ? String(format: "%d:%02d:%02d", h, m, s) : String(format: "%d:%02d", m, s)
    }

    static func whole(_ value: Double) -> Int { Int(value.rounded()) }

    static func grams(_ value: Double) -> String {
        Measurement(value: value, unit: UnitMass.grams)
            .formatted(.measurement(width: .abbreviated, usage: .asProvided,
                                    numberFormatStyle: .number.precision(.fractionLength(0))))
    }

    /// « −1,4 kg », « +0,3 kg ».
    static func signedKilograms(_ value: Double) -> String {
        Measurement(value: (value * 10).rounded() / 10, unit: UnitMass.kilograms)
            .formatted(.measurement(width: .abbreviated, usage: .asProvided,
                                    numberFormatStyle: .number.precision(.fractionLength(0...1)).sign(strategy: .always(includingZero: false))))
    }

    static func kilograms(_ value: Double) -> String {
        Measurement(value: value, unit: UnitMass.kilograms)
            .formatted(.measurement(width: .abbreviated, usage: .asProvided,
                                    numberFormatStyle: .number.precision(.fractionLength(0...1))))
    }
}

/// Le texte de la prochaine action.
extension WidgetSnapshot.NextAction {
    var titleKey: LocalizedStringKey {
        switch self {
        case .resumeWorkout: return "surfaces.widget.next.resumeWorkout"
        case .weighIn: return "surfaces.widget.next.weighIn"
        case .drinkWater: return "surfaces.widget.next.drinkWater"
        case .logMeal: return "surfaces.widget.next.logMeal"
        case .allSet: return "surfaces.widget.next.allSet"
        }
    }

    var symbolName: String {
        switch self {
        case .resumeWorkout: return "dumbbell.fill"
        case .weighIn: return "scalemass.fill"
        case .drinkWater: return "drop.fill"
        case .logMeal: return "fork.knife"
        case .allSet: return "checkmark.circle.fill"
        }
    }
}

/// Ce qu'affiche un widget tant que l'app n'a rien déposé (pas connecté, première installation).
struct WidgetEmptyState: View {
    var body: some View {
        WidgetMessage(titleKey: "surfaces.widget.empty.title", messageKey: "surfaces.widget.empty.message")
    }
}

/// Un widget qui n'a rien à montrer : la mascotte en grand, un titre, quoi faire.
struct WidgetMessage: View {
    let titleKey: LocalizedStringKey
    let messageKey: LocalizedStringKey
    var mascot: WidgetMascot = .hello
    @Environment(\.widgetFamily) private var family

    var body: some View {
        Group {
            switch family {
            case .accessoryRectangular:
                text
            case .systemMedium:
                HStack(spacing: 16) {
                    WidgetMascotImage(mascot: mascot, size: 92, symbol: "sparkles")
                    text
                }
            default:
                VStack(alignment: .leading, spacing: 6) {
                    WidgetMascotImage(mascot: mascot, size: 62, symbol: "sparkles")
                    Spacer(minLength: 0)
                    text
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    private var text: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(titleKey)
                .font(.headline.weight(.heavy))
                .foregroundStyle(WidgetPalette.ink)
                .lineLimit(2)
            Text(messageKey)
                .font(.caption.weight(.medium))
                .foregroundStyle(WidgetPalette.ink2)
                .lineLimit(3)
        }
        .minimumScaleFactor(0.8)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
