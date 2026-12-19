import Foundation

// Les images partagées (séance, record, récap) : format, style et contenu de la carte.
// L'app dessine la carte (logo FADIO en haut à gauche) et la rend en image ; ici, seulement les règles.

/// Le format de l'image partagée.
public enum ShareImageFormat: String, CaseIterable, Sendable {
    /// 9:16, pour une story (1080 × 1920 px).
    case story
    /// 1:1, pour un message ou un fil (1080 × 1080 px).
    case square

    /// Largeur de la carte, en points, avant le rendu.
    public static let canvasWidth: Double = 360
    /// Échelle du rendu : 360 pt × 3 = 1080 px.
    public static let renderScale: Double = 3

    /// Hauteur de la carte, en points.
    public var canvasHeight: Double {
        switch self {
        case .story: return Self.canvasWidth * 16 / 9
        case .square: return Self.canvasWidth
        }
    }

    /// Largeur / hauteur.
    public var aspectRatio: Double { Self.canvasWidth / canvasHeight }

    public var pixelWidth: Int { Int((Self.canvasWidth * Self.renderScale).rounded()) }
    public var pixelHeight: Int { Int((canvasHeight * Self.renderScale).rounded()) }

    /// Combien de chiffres tiennent sur la carte (le carré est plus court).
    public var maxStats: Int {
        switch self {
        case .story: return 4
        case .square: return 3
        }
    }
}

/// Le style de l'image (prototype : Dégradé, Clair, Sticker).
public enum ShareImageStyle: String, CaseIterable, Sendable {
    /// Dégradé de la marque, texte blanc.
    case gradient
    /// Fond lavande clair, texte encre.
    case light
    /// Fond transparent, à poser sur sa propre photo (PNG).
    case sticker

    public var isTransparent: Bool { self == .sticker }
    /// Texte blanc (dégradé, sticker) ou encre (clair).
    public var usesLightText: Bool { self != .light }
}

/// Ce que la carte raconte.
public enum ShareCardKind: String, Sendable {
    case workout
    case record
    case recap
}

/// La période d'un récap.
public enum ShareRecapPeriod: String, CaseIterable, Sendable {
    case week
    case month
    case year
}

/// La pose de la mascotte sur la carte (mêmes noms que `MascotPose` dans l'app).
public enum ShareMascot: String, Sendable {
    case lift
    case celebrate
    case insights
}

/// Un chiffre de la carte. La vue le formate et le traduit selon son genre.
public struct ShareStat: Equatable, Identifiable, Sendable {
    public enum Kind: String, Sendable {
        /// `value` en secondes.
        case duration
        /// `value` en kg (tonnage des séries faites).
        case volume
        /// `value` : séries faites.
        case sets
        /// `value` : exercices.
        case exercises
        /// Record en charge : `value` en kg, `secondary` en répétitions.
        case recordSet
        /// Record en 1RM estimé : `value` en kg.
        case recordOneRep
        /// `value` : séances de la période.
        case sessions
        /// `value` : records de la période.
        case records
        /// `value` : évolution du poids en kg (signée).
        case weightChange
        /// `value` : kcal dépensées (selon l'API).
        case activeKcal
    }

    public var kind: Kind
    public var value: Double
    public var secondary: Double?

    public var id: String { kind.rawValue }

    public init(_ kind: Kind, _ value: Double, secondary: Double? = nil) {
        self.kind = kind
        self.value = value
        self.secondary = secondary
    }
}

/// Le contenu d'une carte partagée : des valeurs typées, jamais de phrases.
public struct ShareCardContent: Equatable, Sendable {
    public var kind: ShareCardKind
    /// Nom de la séance, de l'exercice du record ou du libellé de la période ; nil → titre par défaut de la vue.
    public var title: String?
    /// Le jour de la séance ou du record.
    public var day: DayKey?
    /// La période d'un récap.
    public var period: ShareRecapPeriod?
    /// L'exercice du meilleur record de la séance (sous le chiffre « record »).
    public var highlight: String?
    public var stats: [ShareStat]
    public var mascot: ShareMascot

    public init(kind: ShareCardKind, title: String? = nil, day: DayKey? = nil, period: ShareRecapPeriod? = nil,
                highlight: String? = nil, stats: [ShareStat] = [], mascot: ShareMascot = .lift) {
        self.kind = kind
        self.title = title
        self.day = day
        self.period = period
        self.highlight = highlight
        self.stats = stats
        self.mascot = mascot
    }

    /// Les chiffres qui tiennent dans le format choisi, dans l'ordre d'importance.
    public func stats(for format: ShareImageFormat) -> [ShareStat] {
        Array(stats.prefix(format.maxStats))
    }

    // MARK: Séance

    /// La carte d'une séance terminée. Les sommes (séries, tonnage) ne portent que sur les séries faites,
    /// hors échauffement ; les records et la dépense sont ceux du serveur.
    public static func workout(session: WorkoutSession?, records: [PersonalRecord] = []) -> ShareCardContent {
        var stats: [ShareStat] = []
        let mine = records.filter { session == nil || $0.sessionId == nil || $0.sessionId == session?.id }
        let best = bestRecord(in: mine)

        if let duration = session?.durationSec, duration > 0 {
            stats.append(ShareStat(.duration, duration))
        }
        let done = (session?.exercises ?? []).flatMap { $0.sets ?? [] }
            .filter { $0.isCompleted && $0.setTypeValue != .warmup }
        let volume = done.reduce(0.0) { $0 + Double($1.reps ?? 0) * ($1.weightKg ?? 0) }
        if volume > 0 {
            stats.append(ShareStat(.volume, volume.rounded()))
        }
        // Comme le prototype : durée, volume, puis le record (le chiffre qu'on a envie de montrer).
        if let record = best, let stat = recordStat(record) {
            stats.append(stat)
        }
        if !done.isEmpty {
            stats.append(ShareStat(.sets, Double(done.count)))
        }
        if let kcal = session?.energy?.activeCalories, kcal > 0 {
            stats.append(ShareStat(.activeKcal, kcal.rounded()))
        }
        let exercises = session?.exerciseCount ?? session?.exercises?.count
        if let exercises, exercises > 0, !stats.contains(where: { $0.kind == .sets }) {
            stats.append(ShareStat(.exercises, Double(exercises)))
        }
        return ShareCardContent(kind: .workout, title: session?.name, day: session?.entryDay,
                                highlight: best?.exerciseName, stats: stats,
                                mascot: best == nil ? .lift : .celebrate)
    }

    // MARK: Record

    /// La carte d'un record personnel.
    public static func record(_ record: PersonalRecord) -> ShareCardContent {
        var stats: [ShareStat] = []
        if let stat = recordStat(record) { stats.append(stat) }
        if record.weightKg != nil, record.reps != nil, let e1rm = record.estimatedOneRepMaxKg {
            stats.append(ShareStat(.recordOneRep, e1rm))
        }
        let day = record.achievedAt.flatMap { DayKey(String($0.prefix(10))) }
        return ShareCardContent(kind: .record, title: record.exerciseName, day: day, stats: stats, mascot: .celebrate)
    }

    // MARK: Récap

    /// La carte d'un récap (semaine, mois, année). L'évolution du poids n'apparaît que si on l'a choisie.
    public static func recap(period: ShareRecapPeriod, label: String?, sessions: Int?, volumeKg: Double?,
                             records: Int?, weightChangeKg: Double?, showWeight: Bool) -> ShareCardContent {
        var stats: [ShareStat] = []
        if let sessions { stats.append(ShareStat(.sessions, Double(sessions))) }
        if let volumeKg, volumeKg > 0 { stats.append(ShareStat(.volume, volumeKg.rounded())) }
        if let records { stats.append(ShareStat(.records, Double(records))) }
        if showWeight, let weightChangeKg { stats.append(ShareStat(.weightChange, weightChangeKg)) }
        return ShareCardContent(kind: .recap, title: label, period: period, stats: stats,
                                mascot: (records ?? 0) > 0 ? .celebrate : .insights)
    }

    // MARK: Règles communes

    /// Le record le plus parlant : la plus lourde charge, sinon le meilleur 1RM estimé.
    static func bestRecord(in records: [PersonalRecord]) -> PersonalRecord? {
        let usable = records.filter { recordStat($0) != nil }
        return usable.max { lhs, rhs in recordWeight(lhs) < recordWeight(rhs) }
    }

    private static func recordWeight(_ record: PersonalRecord) -> Double {
        if let weight = record.weightKg { return weight }
        if let e1rm = record.estimatedOneRepMaxKg { return e1rm }
        return record.value ?? 0
    }

    static func recordStat(_ record: PersonalRecord) -> ShareStat? {
        if let weight = record.weightKg, weight > 0, let reps = record.reps, reps > 0 {
            return ShareStat(.recordSet, weight, secondary: Double(reps))
        }
        if let e1rm = record.estimatedOneRepMaxKg, e1rm > 0 { return ShareStat(.recordOneRep, e1rm) }
        if let weight = record.weightKg, weight > 0 { return ShareStat(.recordOneRep, weight) }
        return nil
    }
}

// MARK: Mémoire de l'appareil

/// Ce que l'iPhone retient pour les surfaces (UserDefaults dans l'app, mémoire dans les tests).
public protocol SurfacesMemoryStoring: AnyObject, Sendable {
    func string(for key: String) -> String?
    func setString(_ value: String?, for key: String)
}

public final class InMemorySurfacesStore: SurfacesMemoryStoring, @unchecked Sendable {
    private let lock = NSLock()
    private var values: [String: String] = [:]

    public init() {}

    public func string(for key: String) -> String? { lock.withLock { values[key] } }
    public func setString(_ value: String?, for key: String) { lock.withLock { values[key] = value } }
}

/// Le dernier format et le dernier style choisis : on les repropose au partage suivant.
@MainActor
public final class ShareImagePreferences {
    private let store: SurfacesMemoryStoring
    static let formatKey = "surfaces.share.format"
    static let styleKey = "surfaces.share.style"

    public init(store: SurfacesMemoryStoring) {
        self.store = store
    }

    /// Story par défaut (le format le plus partagé).
    public var format: ShareImageFormat {
        get { store.string(for: Self.formatKey).flatMap(ShareImageFormat.init(rawValue:)) ?? .story }
        set { store.setString(newValue.rawValue, for: Self.formatKey) }
    }

    /// Dégradé par défaut.
    public var style: ShareImageStyle {
        get { store.string(for: Self.styleKey).flatMap(ShareImageStyle.init(rawValue:)) ?? .gradient }
        set { store.setString(newValue.rawValue, for: Self.styleKey) }
    }
}
