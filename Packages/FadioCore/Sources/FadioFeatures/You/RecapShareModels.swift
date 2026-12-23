import Foundation

// Partager « Mes stats » en image : les chiffres partageables, le choix de l'utilisateur, l'habillage.
// Comme l'app web (recapCardModel.js, recapShareImage.js) ; l'app traduit, formate et dessine.

// MARK: Les chiffres

public enum RecapStatGroup: String, CaseIterable, Sendable {
    case training, nutrition, body, recovery
}

/// Tous les chiffres d'une période, dans leur ordre d'affichage.
public enum RecapStatID: String, CaseIterable, Sendable {
    // Entraînement
    case sessions, sessionsPerWeek, activeDays, activeRate, streak, restDays, records, duration, averageSession
    case volume, sets, reps, distance, calories, heartRateAverage, heartRateMax, favourite, bestDay, bestMonth
    // Nutrition
    case kcalInAverage, kcalOutAverage, balanceAverage, kcalInTotal, kcalOutTotal, balanceTotal
    case proteinAverage, carbsAverage, fatAverage, macroSplit, waterAverage, loggedDays
    // Corps
    case stepsAverage, steps, weightDelta, weightStart, weightEnd, bodyFatEnd, bodyFatDelta, waistEnd, waistDelta
    // Récupération
    case sleepAverage, sleepQualityAverage, restingHeartRateAverage, hrvAverage, sorenessAverage, moodAverage

    public var group: RecapStatGroup {
        switch self {
        case .sessions, .sessionsPerWeek, .activeDays, .activeRate, .streak, .restDays, .records, .duration, .averageSession,
             .volume, .sets, .reps, .distance, .calories, .heartRateAverage, .heartRateMax, .favourite, .bestDay, .bestMonth:
            return .training
        case .kcalInAverage, .kcalOutAverage, .balanceAverage, .kcalInTotal, .kcalOutTotal, .balanceTotal,
             .proteinAverage, .carbsAverage, .fatAverage, .macroSplit, .waterAverage, .loggedDays:
            return .nutrition
        case .stepsAverage, .steps, .weightDelta, .weightStart, .weightEnd, .bodyFatEnd, .bodyFatDelta, .waistEnd, .waistDelta:
            return .body
        case .sleepAverage, .sleepQualityAverage, .restingHeartRateAverage, .hrvAverage, .sorenessAverage, .moodAverage:
            return .recovery
        }
    }

    /// Poids et mensurations : jamais sur une image sans un choix explicite, refait à chaque partage.
    public var isPrivate: Bool {
        switch self {
        case .weightDelta, .weightStart, .weightEnd, .bodyFatEnd, .bodyFatDelta, .waistEnd, .waistDelta: return true
        default: return false
        }
    }
}

/// Une valeur typée : la vue choisit l'unité et les mots.
public enum RecapValue: Equatable, Sendable {
    case count(Double)
    /// Au dixième.
    case decimal(Double)
    case ratio(Int, of: Int)
    case percent(Double)
    case days(Int)
    case minutes(Double)
    /// Un tonnage, en kg entiers.
    case volume(Double)
    /// Un poids en kg, au dixième.
    case weight(Double)
    case weightChange(Double)
    case kilometers(Double)
    case kcal(Double)
    case kcalChange(Double)
    case beatsPerMinute(Double)
    case milliseconds(Double)
    case grams(Double)
    case liters(Double)
    case centimeters(Double)
    case centimetersChange(Double)
    case percentChange(Double)
    case outOfFive(Double)
    case named(String, times: Int)
    case day(DayKey)
    case month(MonthKey)
    /// Part des calories, en % : protéines, glucides, lipides.
    case split(protein: Int, carbs: Int, fat: Int)
}

public struct RecapStat: Equatable, Identifiable, Sendable {
    public let id: RecapStatID
    public let value: RecapValue

    public init(id: RecapStatID, value: RecapValue) {
        self.id = id
        self.value = value
    }
}

public enum RecapCatalog {
    /// Les chiffres que la période connaît, dans l'ordre. Un zéro ou une donnée absente n'y figurent pas :
    /// on ne partage pas un 0 qui voudrait dire « non noté ».
    public static func shareable(_ stats: RecapStats) -> [RecapStat] {
        RecapStatID.allCases.compactMap { (id: RecapStatID) -> RecapStat? in
            switch id {
            case .sessions where stats.totals.sessions == 0, .activeDays where stats.totals.activeDays == 0: return nil
            default: return value(of: id, in: stats).map { RecapStat(id: id, value: $0) }
            }
        }
    }

    /// La valeur d'un chiffre ; nil si la période ne la connaît pas.
    public static func value(of id: RecapStatID, in stats: RecapStats) -> RecapValue? {
        switch id.group {
        case .training: return training(id, stats)
        case .nutrition: return nutrition(id, stats)
        case .body: return body(id, stats)
        case .recovery: return recovery(id, stats)
        }
    }

    private static func training(_ id: RecapStatID, _ stats: RecapStats) -> RecapValue? {
        let totals = stats.totals
        let highlights = stats.highlights
        switch id {
        case .sessions: return .count(Double(totals.sessions))
        case .sessionsPerWeek:
            // Sur une semaine, c'est le nombre de séances.
            return stats.period.kind != .week && highlights.sessionsPerWeek > 0 ? .decimal(highlights.sessionsPerWeek) : nil
        case .activeDays: return .ratio(totals.activeDays, of: totals.days)
        case .activeRate: return highlights.activeRate > 0 ? .percent(highlights.activeRate) : nil
        case .streak: return highlights.streak > 0 ? .days(highlights.streak) : nil
        case .restDays: return highlights.restDays > 0 ? .count(Double(highlights.restDays)) : nil
        case .records: return totals.records.map { .count($0) }
        case .duration: return totals.durationMin.map { .minutes($0) }
        case .averageSession: return highlights.averageSessionMin.map { .minutes($0) }
        case .volume: return totals.volumeKg.map { .volume($0) }
        case .sets: return totals.sets.map { .count($0) }
        case .reps: return totals.reps.map { .count($0) }
        case .distance: return totals.distanceKm.map { .kilometers($0) }
        case .calories: return totals.calories.map { .kcal($0) }
        case .heartRateAverage: return highlights.averageHeartRate.map { .beatsPerMinute($0) }
        case .heartRateMax: return highlights.maxHeartRate.map { .beatsPerMinute($0) }
        case .favourite: return highlights.topSessions.first.map { .named($0.name, times: $0.count) }
        case .bestDay: return highlights.bestDay.map { .day($0) }
        case .bestMonth: return stats.bestMonth.map { .month($0) }
        default: return nil
        }
    }

    private static func nutrition(_ id: RecapStatID, _ stats: RecapStats) -> RecapValue? {
        let totals = stats.totals
        let averages = stats.averages
        switch id {
        case .kcalInAverage: return averages.kcalIn.map { .kcal(RecapMath.round($0.value)) }
        case .kcalOutAverage: return averages.kcalOut.map { .kcal(RecapMath.round($0.value)) }
        case .balanceAverage: return averages.balance.map { .kcalChange(RecapMath.round($0.value)) }
        case .kcalInTotal: return totals.kcalIn.map { .kcal($0) }
        case .kcalOutTotal: return totals.kcalOut.map { .kcal($0) }
        // Seulement les jours qui ont les deux : la moyenne × ces jours.
        case .balanceTotal: return averages.balance.map { .kcalChange(RecapMath.round($0.value * Double($0.days))) }
        case .proteinAverage: return averages.protein.map { .grams(RecapMath.round($0.value)) }
        case .carbsAverage: return averages.carbs.map { .grams(RecapMath.round($0.value)) }
        case .fatAverage: return averages.fat.map { .grams(RecapMath.round($0.value)) }
        case .macroSplit: return split(averages)
        case .waterAverage: return averages.water.map { .liters(RecapMath.round1($0.value)) }
        case .loggedDays: return stats.highlights.loggedDays > 0 ? .ratio(stats.highlights.loggedDays, of: totals.days) : nil
        default: return nil
        }
    }

    private static func body(_ id: RecapStatID, _ stats: RecapStats) -> RecapValue? {
        let highlights = stats.highlights
        switch id {
        case .stepsAverage: return stats.averages.steps.map { .count(RecapMath.round($0.value)) }
        case .steps: return stats.totals.steps.map { .count($0) }
        case .weightDelta: return highlights.weight.map { .weightChange($0.delta) }
        case .weightStart: return highlights.weight.map { .weight($0.start) }
        case .weightEnd: return highlights.weight.map { .weight($0.end) }
        case .bodyFatEnd: return highlights.bodyFat.map { .percent($0.end) }
        case .bodyFatDelta: return highlights.bodyFat.flatMap { $0.start != $0.end ? RecapValue.percentChange($0.delta) : nil }
        case .waistEnd: return highlights.waist.map { .centimeters($0.end) }
        case .waistDelta: return highlights.waist.flatMap { $0.start != $0.end ? RecapValue.centimetersChange($0.delta) : nil }
        default: return nil
        }
    }

    private static func recovery(_ id: RecapStatID, _ stats: RecapStats) -> RecapValue? {
        let averages = stats.averages
        switch id {
        case .sleepAverage: return averages.sleepHours.map { .minutes(RecapMath.round($0.value * 60)) }
        case .sleepQualityAverage: return averages.sleepQuality.map { .outOfFive(RecapMath.round1($0.value)) }
        case .restingHeartRateAverage: return averages.restingHeartRate.map { .beatsPerMinute(RecapMath.round($0.value)) }
        case .hrvAverage: return averages.hrv.map { .milliseconds(RecapMath.round($0.value)) }
        case .sorenessAverage: return averages.soreness.map { .outOfFive(RecapMath.round1($0.value)) }
        case .moodAverage: return averages.mood.map { .outOfFive(RecapMath.round1($0.value)) }
        default: return nil
        }
    }

    /// Répartition des calories : protéines et glucides 4 kcal/g, lipides 9 kcal/g.
    private static func split(_ averages: RecapAverages) -> RecapValue? {
        let protein = (averages.protein?.value ?? 0) * 4
        let carbs = (averages.carbs?.value ?? 0) * 4
        let fat = (averages.fat?.value ?? 0) * 9
        let sum = protein + carbs + fat
        guard sum > 0 else { return nil }
        func share(_ part: Double) -> Int { Int(RecapMath.round(part / sum * 100)) }
        return .split(protein: share(protein), carbs: share(carbs), fat: share(fat))
    }
}

// MARK: L'image

/// Les six habillages du web, dans le même ordre. L'image garde ses couleurs, quel que soit le thème de l'iPhone.
public enum RecapShareTheme: String, CaseIterable, Sendable {
    case signature
    case night = "nuit"
    case light = "clair"
    case flame = "flamme"
    case mint = "menthe"
    case gold = "or"
}

/// Ce que l'image montre.
public enum RecapShareLayout: String, CaseIterable, Sendable {
    /// La grille des jours, puis quelques chiffres.
    case calendar
    /// Seulement les chiffres, en grand.
    case numbers
}

/// Les choix du partage.
public struct RecapShareOptions: Equatable, Sendable {
    /// Huit chiffres au plus : quatre lignes de deux, lisibles en story comme en carré.
    public static let maximum = 8
    /// Le poids n'y est pas : il se choisit.
    public static let defaultSelection: Set<RecapStatID> = [.sessions, .activeDays, .duration, .volume, .calories, .stepsAverage]

    public var theme: RecapShareTheme
    public var format: ShareImageFormat
    public var layout: RecapShareLayout
    /// Les chiffres choisis, y compris ceux que cette période ne connaît pas (gardés pour la suivante).
    public var selection: Set<RecapStatID>

    public init(theme: RecapShareTheme = .signature, format: ShareImageFormat = .story, layout: RecapShareLayout = .calendar,
                selection: Set<RecapStatID> = RecapShareOptions.defaultSelection) {
        self.theme = theme
        self.format = format
        self.layout = layout
        self.selection = selection
    }

    /// Combien de chiffres tiennent sur l'image.
    public func capacity(for period: ShareRecapPeriod) -> Int {
        switch layout {
        case .numbers: return Self.maximum
        // Une semaine ne prend qu'une ligne : il reste de la place.
        case .calendar: return format == .story || period == .week ? 6 : 3
        }
    }

    /// Les chiffres choisis que la période connaît, dans l'ordre d'affichage (pas dans celui des appuis).
    public func chosen(from stats: [RecapStat]) -> [RecapStat] {
        Array(stats.filter { selection.contains($0.id) }.prefix(Self.maximum))
    }

    /// Ceux que l'image montre.
    public func visible(from stats: [RecapStat], period: ShareRecapPeriod) -> [RecapStat] {
        Array(chosen(from: stats).prefix(capacity(for: period)))
    }

    public func canAdd(to stats: [RecapStat]) -> Bool { chosen(from: stats).count < Self.maximum }

    /// Ajoute ou retire un chiffre ; sans effet si l'image est pleine.
    public mutating func toggle(_ id: RecapStatID, in stats: [RecapStat]) {
        if selection.contains(id) {
            selection.remove(id)
        } else if canAdd(to: stats) {
            selection.insert(id)
        }
    }
}

/// Les derniers choix, gardés sur l'iPhone. Le format est commun à toutes les images partagées.
/// Poids et mensurations ne sont pas retenus : il faut les choisir à chaque fois.
@MainActor
public final class RecapSharePreferences {
    static let themeKey = "you.recap.share.theme"
    static let layoutKey = "you.recap.share.layout"
    static let selectionKey = "you.recap.share.selection"

    private let store: any SurfacesMemoryStoring
    private let shared: ShareImagePreferences

    public init(store: any SurfacesMemoryStoring) {
        self.store = store
        shared = ShareImagePreferences(store: store)
    }

    public var options: RecapShareOptions {
        get {
            var options = RecapShareOptions(format: shared.format)
            if let theme = store.string(for: Self.themeKey).flatMap(RecapShareTheme.init(rawValue:)) { options.theme = theme }
            if let layout = store.string(for: Self.layoutKey).flatMap(RecapShareLayout.init(rawValue:)) { options.layout = layout }
            if let text = store.string(for: Self.selectionKey) {
                let ids = text.split(separator: ",").compactMap { RecapStatID(rawValue: String($0)) }.filter { !$0.isPrivate }
                if !ids.isEmpty { options.selection = Set(ids) }
            }
            return options
        }
        set {
            store.setString(newValue.theme.rawValue, for: Self.themeKey)
            store.setString(newValue.layout.rawValue, for: Self.layoutKey)
            let kept = RecapStatID.allCases.filter { newValue.selection.contains($0) && !$0.isPrivate }
            store.setString(kept.map(\.rawValue).joined(separator: ","), for: Self.selectionKey)
            shared.format = newValue.format
        }
    }
}
