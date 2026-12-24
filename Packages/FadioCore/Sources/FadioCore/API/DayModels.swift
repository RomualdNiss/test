import Foundation

// MARK: - Entrée d'une journée

/// Une journée enregistrée (`GET /entries`, `entry` de `/days/:date`, réponse de `POST /entries`).
/// Les totaux (`kcalOut`, `balance`, `tef`) sont calculés par le serveur : l'app ne les recalcule pas.
///
/// Les mensurations sont des champs de premier niveau (`waistCm`…) ; un objet
/// `mensurations` imbriqué est aussi lu. `session` et `poop` sont des textes
/// (un booléen devient 1 ou 0).
public struct DayEntry: Decodable, Equatable, Sendable {
    public var id: FlexibleID?
    public var date: String?
    public var kcalIn: Double?
    public var kcalOut: Double?
    public var balance: Double?
    public var tef: Double?
    /// Protéines, glucides, lipides (g).
    public var p: Double?
    public var c: Double?
    public var f: Double?
    public var steps: Double?
    public var sessionSteps: Double?
    /// Eau (L).
    public var water: Double?
    /// Autres boissons (L).
    public var otherDrink: Double?
    /// Poids (kg).
    public var weight: Double?
    public var session: String?
    public var sessionDurationMin: Double?
    public var sessionCals: Double?
    public var sleepHours: Double?
    public var sleepQuality: Double?
    public var restingHr: Double?
    public var hrv: Double?
    public var soreness: Double?
    public var mood: Double?
    public var restDay: Bool?
    public var notes: String?
    public var poop: String?
    public var excludeFromStats: Bool?
    public var waistCm: Double?
    public var hipsCm: Double?
    public var chestCm: Double?
    public var armCm: Double?
    public var thighCm: Double?
    public var neckCm: Double?
    public var bodyFatPercent: Double?
    public var updatedAt: String?

    public init(id: FlexibleID? = nil, date: String? = nil) {
        self.id = id
        self.date = date
    }

    public var day: DayKey? { date.flatMap { DayKey(String($0.prefix(10))) } }

    /// Vrai si une mensuration au moins est renseignée.
    public var hasMeasurements: Bool {
        [waistCm, hipsCm, chestCm, armCm, thighCm, neckCm].contains { $0 != nil }
    }

    private static let measurementKeys = ["waistCm", "hipsCm", "chestCm", "armCm", "thighCm", "neckCm"]

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: LenientKey.self)
        func d(_ name: String) -> Double? { c.lenientDouble(LenientKey(name)) }
        id = c.lenient(FlexibleID.self, LenientKey("id"))
        date = c.lenientString(LenientKey("date"))
        kcalIn = d("kcalIn")
        kcalOut = d("kcalOut")
        balance = d("balance")
        tef = d("tef")
        p = d("p")
        self.c = d("c")
        f = d("f")
        steps = d("steps")
        sessionSteps = d("sessionSteps")
        water = d("water")
        otherDrink = d("otherDrink")
        // La base garde 0 pour « pas de pesée » (colonne non nulle) : un poids, une durée de sommeil, une
        // FC de repos ou une VFC à 0 n'existent pas, ce sont des mesures absentes. Jamais « 0 kg » à l'écran.
        func measured(_ name: String) -> Double? { d(name).flatMap { $0 > 0 ? $0 : nil } }
        weight = measured("weight")
        session = c.lenientString(LenientKey("session"))
        sessionDurationMin = d("sessionDurationMin")
        sessionCals = d("sessionCals")
        sleepHours = measured("sleepHours")
        sleepQuality = d("sleepQuality")
        restingHr = measured("restingHr")
        hrv = measured("hrv")
        soreness = d("soreness")
        mood = d("mood")
        restDay = c.lenientBool(LenientKey("restDay"))
        notes = c.lenientString(LenientKey("notes"))
        poop = c.lenientString(LenientKey("poop")) ?? c.lenientBool(LenientKey("poop")).map { $0 ? "1" : "0" }
        excludeFromStats = c.lenientBool(LenientKey("excludeFromStats"))
        bodyFatPercent = d("bodyFatPercent")
        updatedAt = c.lenientString(LenientKey("updatedAt"))

        let nested = c.lenient([String: LenientNumber].self, LenientKey("mensurations"))
        func m(_ name: String) -> Double? { d(name) ?? nested?[name]?.value }
        waistCm = m("waistCm")
        hipsCm = m("hipsCm")
        chestCm = m("chestCm")
        armCm = m("armCm")
        thighCm = m("thighCm")
        neckCm = m("neckCm")
    }
}

/// Un nombre tolérant isolé (pour un dictionnaire de valeurs).
struct LenientNumber: Decodable, Equatable, Sendable {
    let value: Double?

    init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if let double = try? c.decode(Double.self) {
            value = double
        } else if let text = try? c.decode(String.self) {
            value = Double(text.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ",", with: "."))
        } else {
            value = nil
        }
    }
}

// MARK: - Journée calculée

/// `GET /days/:date` : énergie, objectifs du jour et statuts, calculés par le serveur
/// avec les réglages en vigueur ce jour-là.
public struct DaySummary: Decodable, Equatable, Sendable {
    public typealias Entry = DayEntry

    public struct Energy: Decodable, Equatable, Sendable {
        public var kcalIn: Double?
        public var tef: Double?
        public var kcalOut: Double?
        public var balance: Double?
        public var activeKcal: Double?

        private enum CodingKeys: String, CodingKey { case kcalIn, tef, kcalOut, balance, activeKcal }

        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            kcalIn = c.lenientDouble(.kcalIn)
            tef = c.lenientDouble(.tef)
            kcalOut = c.lenientDouble(.kcalOut)
            balance = c.lenientDouble(.balance)
            activeKcal = c.lenientDouble(.activeKcal)
        }
    }

    public struct Goals: Decodable, Equatable, Sendable {
        public struct Macros: Decodable, Equatable, Sendable {
            public var proteinGoal: Double?
            public var carbsGoal: Double?
            public var fatGoal: Double?

            private enum CodingKeys: String, CodingKey { case proteinGoal, carbsGoal, fatGoal }

            public init(from decoder: Decoder) throws {
                let c = try decoder.container(keyedBy: CodingKeys.self)
                proteinGoal = c.lenientDouble(.proteinGoal)
                carbsGoal = c.lenientDouble(.carbsGoal)
                fatGoal = c.lenientDouble(.fatGoal)
            }
        }

        /// L'apport visé ce jour, bonus adaptatif compris.
        public var kcalIn: Double?
        public var kcalInBase: Double?
        public var kcalInAdaptiveBonus: Double?
        public var kcalInAdaptive: Bool?
        public var macros: Macros?
        public var activeKcal: Double?
        public var totalOut: Double?
        public var balance: Double?
        public var steps: Double?
        /// Litres.
        public var hydration: Double?

        private enum CodingKeys: String, CodingKey {
            case kcalIn, kcalInBase, kcalInAdaptiveBonus, kcalInAdaptive, macros, activeKcal, totalOut, balance, steps, hydration
        }

        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            kcalIn = c.lenientDouble(.kcalIn)
            kcalInBase = c.lenientDouble(.kcalInBase)
            kcalInAdaptiveBonus = c.lenientDouble(.kcalInAdaptiveBonus)
            kcalInAdaptive = c.lenientBool(.kcalInAdaptive)
            macros = c.lenient(Macros.self, .macros)
            activeKcal = c.lenientDouble(.activeKcal)
            totalOut = c.lenientDouble(.totalOut)
            balance = c.lenientDouble(.balance)
            steps = c.lenientDouble(.steps)
            hydration = c.lenientDouble(.hydration)
        }
    }

    /// Le statut d'un indicateur (`under`, `on_target`, `over`… : on garde le texte).
    public struct StatusItem: Decodable, Equatable, Sendable {
        public var status: String?
        public var remaining: Double?

        private enum CodingKeys: String, CodingKey { case status, remaining }

        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            status = c.lenientString(.status)
            remaining = c.lenientDouble(.remaining)
        }

        /// L'apport dit `on_target` ; la balance dit `achieved` (sinon `adjust`, `beyond`, `opposite`).
        public var isOnTarget: Bool { status == "on_target" || status == "achieved" }
        public var isOver: Bool { status == "over" }
    }

    /// Les statuts par indicateur. Les indicateurs inconnus restent lisibles par leur nom.
    public struct Status: Decodable, Equatable, Sendable {
        public var items: [String: StatusItem]

        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: LenientKey.self)
            var items: [String: StatusItem] = [:]
            for key in c.allKeys {
                if let item = c.lenient(StatusItem.self, key) { items[key.stringValue] = item }
            }
            self.items = items
        }

        public subscript(name: String) -> StatusItem? { items[name] }
        public var kcalIn: StatusItem? { items["kcalIn"] }
        public var balance: StatusItem? { items["balance"] }
        public var steps: StatusItem? { items["steps"] }
        public var hydration: StatusItem? { items["hydration"] }
    }

    /// L'eau qui reste à boire (litres, 0 une fois l'objectif atteint) ; `nil` sans objectif. Le serveur ne rend de
    /// statut que pour l'apport et la balance : pour l'eau et les pas, le reste se lit sur l'objectif et la journée.
    public func waterRemaining(extra: Double = 0) -> Double? {
        if let remaining = status?.hydration?.remaining { return max(remaining - extra, 0) }
        guard let goal = goals?.hydration, goal > 0 else { return nil }
        return max(goal - (entry?.water ?? 0) - extra, 0)
    }

    /// Les pas qui restent à faire (0 une fois l'objectif atteint) ; `nil` sans objectif, en plan Facile, ou tant
    /// qu'aucun pas n'est arrivé (la base garde 0 par défaut : on ne sait pas ce qu'il reste).
    public var stepsRemaining: Double? {
        guard planLevel != "easy" else { return nil }
        if let remaining = status?.steps?.remaining { return max(remaining, 0) }
        guard let goal = goals?.steps, goal > 0, let steps = entry?.steps, steps > 0 else { return nil }
        return max(goal - steps, 0)
    }

    public let date: String
    public var hasEntry: Bool?
    /// Le niveau du plan d'énergie (`beginner`, `intermediate`…).
    public var planLevel: String?
    public var entry: DayEntry?
    public var energy: Energy?
    public var goals: Goals?
    public var status: Status?

    private enum CodingKeys: String, CodingKey { case date, hasEntry, planLevel, entry, energy, goals, status }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        guard let date = c.lenientString(.date) else {
            throw DecodingError.keyNotFound(CodingKeys.date, .init(codingPath: c.codingPath, debugDescription: "date manquante"))
        }
        self.date = date
        hasEntry = c.lenientBool(.hasEntry)
        planLevel = c.lenientString(.planLevel)
        entry = c.lenient(DayEntry.self, .entry)
        energy = c.lenient(Energy.self, .energy)
        goals = c.lenient(Goals.self, .goals)
        status = c.lenient(Status.self, .status)
    }

    public var day: DayKey? { DayKey(String(date.prefix(10))) }
}

// MARK: - Écritures d'une journée

/// Horodatage ISO 8601 avec millisecondes, en UTC (`2026-12-16T18:30:00.000Z`), pour `clientUpdatedAt`.
public enum ClientTimestamp {
    public static func string(from date: Date) -> String {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        formatter.timeZone = TimeZone(identifier: "UTC")
        return formatter.string(from: date)
    }
}

/// Désigne une journée à modifier ou supprimer : par sa date (créée si besoin) ou son identifiant.
public enum EntryReference: Equatable, Sendable {
    case date(DayKey)
    case id(FlexibleID)

    var pathComponent: String {
        switch self {
        case .date(let day): return day.rawValue
        case .id(let id): return LenientPath.component(id.rawValue)
        }
    }
}

/// Les champs d'une journée, pour `POST /entries` (crée ou remplace) et `PATCH /entries/:idOrDate`.
/// Seuls les champs non nuls partent.
public struct EntryFields: Encodable, Equatable, Sendable {
    public var date: DayKey?
    public var kcalIn: Double?
    public var p: Double?
    public var c: Double?
    public var f: Double?
    public var steps: Double?
    public var sessionSteps: Double?
    public var water: Double?
    public var otherDrink: Double?
    public var weight: Double?
    public var session: String?
    public var sessionDurationMin: Double?
    public var sessionCals: Double?
    public var sleepHours: Double?
    public var sleepQuality: Double?
    public var restingHr: Double?
    public var hrv: Double?
    public var soreness: Double?
    public var mood: Double?
    public var restDay: Bool?
    public var notes: String?
    public var poop: String?
    public var excludeFromStats: Bool?
    public var waistCm: Double?
    public var hipsCm: Double?
    public var chestCm: Double?
    public var armCm: Double?
    public var thighCm: Double?
    public var neckCm: Double?
    public var bodyFatPercent: Double?
    /// Horodatage de la modification locale (`ClientTimestamp`) : un 409 protège une version serveur plus récente.
    public var clientUpdatedAt: String?
    /// Saute le contrôle de `clientUpdatedAt` (valeur absolue).
    public var force: Bool?

    public init(date: DayKey? = nil, kcalIn: Double? = nil, p: Double? = nil, c: Double? = nil, f: Double? = nil,
                steps: Double? = nil, water: Double? = nil, weight: Double? = nil, sleepHours: Double? = nil,
                notes: String? = nil, clientUpdatedAt: String? = nil, force: Bool? = nil) {
        self.date = date
        self.kcalIn = kcalIn
        self.p = p
        self.c = c
        self.f = f
        self.steps = steps
        self.water = water
        self.weight = weight
        self.sleepHours = sleepHours
        self.notes = notes
        self.clientUpdatedAt = clientUpdatedAt
        self.force = force
    }
}

// MARK: - Ajout rapide

/// Le type d'un ajout rapide. `hydration`, `meal`, `steps` et `session` ajoutent ; `weight` et `recovery` remplacent.
public enum QuickLogType: String, Codable, CaseIterable, Sendable {
    case hydration, meal, steps, session, weight, recovery

    /// Vrai quand les valeurs s'ajoutent à celles du jour (un rejeu sans clé d'idempotence compterait deux fois).
    public var isAdditive: Bool {
        switch self {
        case .hydration, .meal, .steps, .session: return true
        case .weight, .recovery: return false
        }
    }
}

/// Corps de `POST /quick-entry/log`. Construire avec les fabriques (`.hydration(…)`, `.meal(…)`…).
public struct QuickLog: Encodable, Equatable, Sendable {
    public var date: DayKey?
    public var type: QuickLogType
    public var kcalIn: Double?
    public var p: Double?
    public var c: Double?
    public var f: Double?
    public var steps: Double?
    public var water: Double?
    public var otherDrink: Double?
    public var weight: Double?
    public var session: String?
    public var sessionCals: Double?
    public var sessionDurationMin: Double?
    public var sleepHours: Double?
    public var sleepQuality: Double?
    public var restingHr: Double?
    public var hrv: Double?
    public var soreness: Double?
    public var mood: Double?
    public var restDay: Bool?
    public var notes: String?
    public var templateId: FlexibleID?
    public var clientMutationId: String?
    public var clientUpdatedAt: String?

    public init(type: QuickLogType, date: DayKey?) {
        self.type = type
        self.date = date
    }

    /// Ajoute de l'eau et/ou d'autres boissons (litres).
    public static func hydration(water: Double? = nil, otherDrink: Double? = nil, on day: DayKey?) -> QuickLog {
        var log = QuickLog(type: .hydration, date: day)
        log.water = water
        log.otherDrink = otherDrink
        return log
    }

    /// Ajoute des kcal et des macros (g).
    public static func meal(kcal: Double?, protein: Double? = nil, carbs: Double? = nil, fat: Double? = nil, on day: DayKey?) -> QuickLog {
        var log = QuickLog(type: .meal, date: day)
        log.kcalIn = kcal
        log.p = protein
        log.c = carbs
        log.f = fat
        return log
    }

    /// Ajoute des pas.
    public static func steps(_ steps: Double, on day: DayKey?) -> QuickLog {
        var log = QuickLog(type: .steps, date: day)
        log.steps = steps
        return log
    }

    /// Ajoute une séance (durée, kcal, pas).
    public static func session(durationMin: Double? = nil, kcal: Double? = nil, steps: Double? = nil,
                               label: String? = nil, on day: DayKey?) -> QuickLog {
        var log = QuickLog(type: .session, date: day)
        log.sessionDurationMin = durationMin
        log.sessionCals = kcal
        log.steps = steps
        log.session = label
        return log
    }

    /// Remplace le poids du jour (kg).
    public static func weight(_ kg: Double, on day: DayKey?) -> QuickLog {
        var log = QuickLog(type: .weight, date: day)
        log.weight = kg
        return log
    }

    /// Remplace les valeurs de récupération du jour.
    public static func recovery(sleepHours: Double? = nil, sleepQuality: Double? = nil, restingHr: Double? = nil,
                                hrv: Double? = nil, soreness: Double? = nil, mood: Double? = nil, restDay: Bool? = nil,
                                on day: DayKey?) -> QuickLog {
        var log = QuickLog(type: .recovery, date: day)
        log.sleepHours = sleepHours
        log.sleepQuality = sleepQuality
        log.restingHr = restingHr
        log.hrv = hrv
        log.soreness = soreness
        log.mood = mood
        log.restDay = restDay
        return log
    }

    /// Rejoue un modèle d'ajout rapide (ses valeurs + `templateId`). `nil` si son type est inconnu.
    public static func template(_ template: QuickTemplate, on day: DayKey?) -> QuickLog? {
        guard let type = template.typeValue else { return nil }
        var log = QuickLog(type: type, date: day)
        let payload = template.payload ?? QuickTemplatePayload()
        log.kcalIn = payload.kcalIn
        log.p = payload.p
        log.c = payload.c
        log.f = payload.f
        log.steps = payload.steps
        log.water = payload.water
        log.otherDrink = payload.otherDrink
        log.weight = payload.weight
        log.sessionCals = payload.sessionCals
        log.sessionDurationMin = payload.sessionDurationMin
        log.templateId = template.id
        return log
    }
}

/// Réponse de `POST /quick-entry/log`.
public struct QuickLogResult: Decodable, Equatable, Sendable {
    public var ok: Bool?
    public var idempotencyKey: String?
    /// Vrai quand le serveur a reconnu un rejeu (rien n'a été réécrit).
    public var duplicate: Bool?
    public var entry: DayEntry?

    private enum CodingKeys: String, CodingKey { case ok, idempotencyKey, duplicate, entry }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        ok = c.lenientBool(.ok)
        idempotencyKey = c.lenientString(.idempotencyKey)
        duplicate = c.lenientBool(.duplicate)
        entry = c.lenient(DayEntry.self, .entry)
    }
}

/// Les valeurs d'un modèle d'ajout rapide.
public struct QuickTemplatePayload: Codable, Equatable, Sendable {
    public var kcalIn: Double?
    public var p: Double?
    public var c: Double?
    public var f: Double?
    public var steps: Double?
    public var water: Double?
    public var otherDrink: Double?
    public var weight: Double?
    public var sessionCals: Double?
    public var sessionDurationMin: Double?

    public init(kcalIn: Double? = nil, p: Double? = nil, c: Double? = nil, f: Double? = nil, steps: Double? = nil,
                water: Double? = nil, otherDrink: Double? = nil, weight: Double? = nil, sessionCals: Double? = nil,
                sessionDurationMin: Double? = nil) {
        self.kcalIn = kcalIn
        self.p = p
        self.c = c
        self.f = f
        self.steps = steps
        self.water = water
        self.otherDrink = otherDrink
        self.weight = weight
        self.sessionCals = sessionCals
        self.sessionDurationMin = sessionDurationMin
    }

    private enum CodingKeys: String, CodingKey {
        case kcalIn, p, c, f, steps, water, otherDrink, weight, sessionCals, sessionDurationMin
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        kcalIn = c.lenientDouble(.kcalIn)
        p = c.lenientDouble(.p)
        self.c = c.lenientDouble(.c)
        f = c.lenientDouble(.f)
        steps = c.lenientDouble(.steps)
        water = c.lenientDouble(.water)
        otherDrink = c.lenientDouble(.otherDrink)
        weight = c.lenientDouble(.weight)
        sessionCals = c.lenientDouble(.sessionCals)
        sessionDurationMin = c.lenientDouble(.sessionDurationMin)
    }
}

/// Un modèle d'ajout rapide (`GET /quick-entry/templates`).
public struct QuickTemplate: Decodable, Equatable, Identifiable, Sendable {
    public let id: FlexibleID
    public var name: String?
    public var type: String?
    public var isFavorite: Bool?
    public var payload: QuickTemplatePayload?

    public var typeValue: QuickLogType? { type.flatMap(QuickLogType.init(rawValue:)) }

    private enum CodingKeys: String, CodingKey { case id, name, type, isFavorite, payload }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(FlexibleID.self, forKey: .id)
        name = c.lenientString(.name)
        type = c.lenientString(.type)
        isFavorite = c.lenientBool(.isFavorite)
        payload = c.lenient(QuickTemplatePayload.self, .payload)
    }
}

/// Corps de `POST /quick-entry/templates`.
public struct QuickTemplateDraft: Encodable, Equatable, Sendable {
    public var name: String
    public var type: QuickLogType
    public var isFavorite: Bool?
    public var payload: QuickTemplatePayload

    public init(name: String, type: QuickLogType, isFavorite: Bool? = nil, payload: QuickTemplatePayload) {
        self.name = name
        self.type = type
        self.isFavorite = isFavorite
        self.payload = payload
    }
}

/// Corps de `PATCH /quick-entry/templates/:id` : seuls les champs non nuls partent.
public struct QuickTemplatePatch: Encodable, Equatable, Sendable {
    public var name: String?
    public var type: QuickLogType?
    public var isFavorite: Bool?
    public var payload: QuickTemplatePayload?

    public init(name: String? = nil, type: QuickLogType? = nil, isFavorite: Bool? = nil, payload: QuickTemplatePayload? = nil) {
        self.name = name
        self.type = type
        self.isFavorite = isFavorite
        self.payload = payload
    }
}

// MARK: - Activités

/// Une activité récurrente (sport, geste suivi), désignée par sa clé.
public struct Activity: Decodable, Equatable, Identifiable, Sendable {
    public let key: String
    public var label: String?
    public var active: Bool?

    public var id: String { key }

    private enum CodingKeys: String, CodingKey { case key, label, active }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        guard let key = c.lenientString(.key) else {
            throw DecodingError.keyNotFound(CodingKeys.key, .init(codingPath: c.codingPath, debugDescription: "key manquante"))
        }
        self.key = key
        label = c.lenientString(.label)
        active = c.lenientBool(.active)
    }
}

/// Une activité à créer, ou un élément de la liste complète (`PUT /activities`).
public struct ActivityDraft: Encodable, Equatable, Sendable {
    public var key: String
    public var label: String
    public var active: Bool?

    public init(key: String, label: String, active: Bool? = nil) {
        self.key = key
        self.label = label
        self.active = active
    }
}

/// Corps de `PATCH /activities/:key`.
public struct ActivityPatch: Encodable, Equatable, Sendable {
    public var label: String?
    public var active: Bool?

    public init(label: String? = nil, active: Bool? = nil) {
        self.label = label
        self.active = active
    }
}

// MARK: - Mois

/// Un mois `YYYY-MM`.
public struct MonthKey: Hashable, Comparable, Codable, Sendable, CustomStringConvertible {
    public let year: Int
    public let month: Int

    public init?(_ string: String) {
        let parts = string.split(separator: "-", omittingEmptySubsequences: false)
        guard parts.count == 2, parts[0].count == 4, parts[1].count == 2,
              let y = Int(parts[0]), let m = Int(parts[1]), (1...12).contains(m) else { return nil }
        year = y
        month = m
    }

    /// Le mois qui contient ce jour.
    public init(_ day: DayKey) {
        year = day.year
        month = day.month
    }

    public var rawValue: String { String(format: "%04d-%02d", year, month) }
    public var description: String { rawValue }

    public static func < (lhs: MonthKey, rhs: MonthKey) -> Bool {
        (lhs.year, lhs.month) < (rhs.year, rhs.month)
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        let text = try c.decode(String.self)
        guard let key = MonthKey(String(text.prefix(7))) else {
            throw DecodingError.dataCorruptedError(in: c, debugDescription: "Mois invalide : \(text)")
        }
        self = key
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        try c.encode(rawValue)
    }
}

/// Le focus d'un mois (`GET /month-focus?month=`), rendu à plat ou sous `focus`.
public struct MonthFocus: Decodable, Equatable, Sendable {
    public var month: String?
    public var focus: String?

    private enum CodingKeys: String, CodingKey { case month, focus }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        month = c.lenientString(.month)
        if let text = c.lenientString(.focus) {
            focus = text
        } else if let nested = c.lenient(MonthFocus.self, .focus) {
            focus = nested.focus
            month = month ?? nested.month
        }
    }
}

/// Le PATCH remplace la liste entière. Préserver aussi les objectifs numériques et automatiques.
public struct MonthGoalItem: Codable, Equatable, Sendable {
    public var id: FlexibleID?
    public var label: String?
    public var done: Bool? {
        didSet { outcome = done == true ? "achieved" : nil }
    }
    public var target: Double?
    private var outcome: String?
    private var metadata: [String: String] = [:]
    private var value: Double?
    private static let fields = ["type", "metric", "priority", "direction", "unit", "note"]

    public init(id: FlexibleID? = nil, label: String, done: Bool? = nil, target: Double? = nil) {
        self.id = id
        self.label = label
        self.done = done
        self.outcome = done == true ? "achieved" : nil
        self.target = target
        metadata["type"] = target == nil ? "check" : "number"
    }


    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: LenientKey.self)
        id = c.lenient(FlexibleID.self, LenientKey("id"))
        label = ["label", "title", "text", "name"].lazy.compactMap { c.lenientString(LenientKey($0)) }.first
        outcome = c.lenientString(LenientKey("outcome"))
        done = outcome.map { $0 == "achieved" } ?? ["done", "completed", "achieved"].lazy.compactMap { c.lenientBool(LenientKey($0)) }.first
        if outcome == nil && done == true { outcome = "achieved" }
        for field in Self.fields { metadata[field] = c.lenientString(LenientKey(field)) }
        value = c.lenientDouble(LenientKey("value"))
        target = c.lenientDouble(LenientKey("target"))
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: LenientKey.self)
        try c.encodeIfPresent(id, forKey: LenientKey("id"))
        try c.encodeIfPresent(label, forKey: LenientKey("title"))
        try c.encodeIfPresent(outcome, forKey: LenientKey("outcome"))
        try c.encodeIfPresent(target, forKey: LenientKey("target"))
        try c.encodeIfPresent(value, forKey: LenientKey("value"))
        for (key, text) in metadata { try c.encode(text, forKey: LenientKey(key)) }
    }
}

/// Les objectifs d'un mois.
public struct MonthGoals: Decodable, Equatable, Sendable {
    public var month: String?
    public var goals: [MonthGoalItem]

    private enum CodingKeys: String, CodingKey { case month, goals }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        month = c.lenientString(.month)
        goals = c.lenient(LenientList<MonthGoalItem>.self, .goals)?.items ?? []
    }

    public var monthKey: MonthKey? { month.flatMap { MonthKey(String($0.prefix(7))) } }
}

/// `GET /month-goals?months=` : un élément par mois demandé.
public struct MonthGoalsList: Decodable, Equatable, Sendable {
    public var months: [MonthGoals]

    public init(from decoder: Decoder) throws {
        months = try LenientList<MonthGoals>(from: decoder).items
    }

    public func goals(for month: MonthKey) -> MonthGoals? {
        months.first { $0.monthKey == month }
    }
}

/// Réponse de `PATCH /month-goals/:month`.
public struct MonthGoalsSaveResult: Decodable, Equatable, Sendable {
    public var ok: Bool?
    public var month: MonthGoals?

    private enum CodingKeys: String, CodingKey { case ok, month }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        ok = c.lenientBool(.ok)
        month = c.lenient(MonthGoals.self, .month)
    }
}
