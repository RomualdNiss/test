import Foundation
import Observation

// Imports d'historique depuis d'autres apps (lot Profil de la refonte) : MyFitnessPal (journal
// alimentaire CSV) et Hevy (séances CSV). Mêmes règles de lecture que l'app web
// (src/lib/mfpImport.js et src/lib/hevyImport.js du backend de référence).

public enum CSVReader {
    /// Lignes de champs : guillemets, `""` échappés, retours à la ligne dans un champ, CRLF.
    public static func rows(_ text: String, delimiter: Character) -> [[String]] {
        var rows: [[String]] = []
        var row: [String] = []
        var field = ""
        var quoted = false
        var iterator = Array(text).makeIterator()
        var pending: Character? = nil
        func next() -> Character? {
            if let p = pending { pending = nil; return p }
            return iterator.next()
        }
        while let ch = next() {
            if quoted {
                if ch == "\"" {
                    let following = next()
                    if following == "\"" {
                        field.append("\"")
                    } else {
                        quoted = false
                        pending = following
                    }
                } else {
                    field.append(ch)
                }
            } else if ch == "\"" {
                quoted = true
            } else if ch == delimiter {
                row.append(field)
                field = ""
            } else if ch == "\n" || ch == "\r" || ch == "\r\n" {
                row.append(field)
                field = ""
                rows.append(row)
                row = []
            } else {
                field.append(ch)
            }
        }
        if !field.isEmpty || !row.isEmpty {
            row.append(field)
            rows.append(row)
        }
        return rows.filter { $0.contains { !$0.trimmingCharacters(in: .whitespaces).isEmpty } }
    }

    /// Le séparateur le plus présent sur la première ligne (`,` par défaut).
    public static func delimiter(of text: String) -> Character {
        let first = text.split(whereSeparator: { $0 == "\n" || $0 == "\r" || $0 == "\r\n" })
            .first { !$0.trimmingCharacters(in: .whitespaces).isEmpty } ?? ""
        let commas = first.filter { $0 == "," }.count
        let semicolons = first.filter { $0 == ";" }.count
        let tabs = first.filter { $0 == "\t" }.count
        if tabs > commas && tabs > semicolons { return "\t" }
        if semicolons > commas { return ";" }
        return ","
    }

    /// Minuscules, sans accents, ponctuation en espaces.
    public static func normalize(_ text: String) -> String {
        let folded = text.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "en_US_POSIX")).lowercased()
        let mapped = folded.map { ($0.isLetter && $0.isASCII) || ($0.isNumber && $0.isASCII) ? String($0) : " " }.joined()
        return mapped.split(separator: " ").joined(separator: " ")
    }

    /// Un nombre écrit `12,5`, `12.5` ou `1 250 kcal`.
    public static func number(_ text: String?) -> Double {
        let cleaned = (text ?? "").replacingOccurrences(of: ",", with: ".").filter { $0.isNumber || $0 == "." || $0 == "-" }
        return Double(cleaned) ?? 0
    }

    static func column(_ header: [String], _ needles: [String]) -> Int? {
        header.firstIndex { name in needles.contains { name.contains($0) } }
    }

    static func cell(_ fields: [String], _ index: Int?) -> String {
        guard let index, fields.indices.contains(index) else { return "" }
        return fields[index].trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

/// Pourquoi un fichier n'a rien donné.
public enum HistoryImportIssue: String, Equatable, Sendable {
    case empty, unrecognized, noRows, tooLarge
}

// MARK: MyFitnessPal

public struct MyFitnessPalParse: Equatable, Sendable {
    public var items: [MyFitnessPalImportItem]
    public var days: Int
    public var issue: HistoryImportIssue?
}

public enum MyFitnessPalCSV {
    public static func parse(_ text: String) -> MyFitnessPalParse {
        let rows = CSVReader.rows(text, delimiter: CSVReader.delimiter(of: text))
        guard rows.count >= 2 else { return MyFitnessPalParse(items: [], days: 0, issue: .empty) }
        let header = rows[0].map(CSVReader.normalize)
        let date = CSVReader.column(header, ["date"])
        let meal = CSVReader.column(header, ["meal"])
        let name = CSVReader.column(header, ["food name", "food", "aliment"])
        let kcal = CSVReader.column(header, ["calories", "energy", "energie"])
        let protein = CSVReader.column(header, ["protein", "proteine"])
        let carbs = CSVReader.column(header, ["carbohydrate", "carbs", "glucide"])
        let fat = header.firstIndex { (name: String) -> Bool in
            guard name.contains("fat") || name.contains("lipide") else { return false }
            return !["satur", "trans", "poly", "mono"].contains { (part: String) -> Bool in name.contains(part) }
        }
        let saturated = CSVReader.column(header, ["saturated fat", "ag satur"])
        let fiber = CSVReader.column(header, ["fiber", "fibre"])
        let sugar = CSVReader.column(header, ["sugar", "sucre"])
        let sodium = CSVReader.column(header, ["sodium"])
        guard date != nil, kcal != nil, name != nil || meal != nil else {
            return MyFitnessPalParse(items: [], days: 0, issue: .unrecognized)
        }
        func optional(_ fields: [String], _ index: Int?) -> Double? {
            index == nil ? nil : max(0, CSVReader.number(CSVReader.cell(fields, index)))
        }
        var items: [MyFitnessPalImportItem] = []
        var days = Set<DayKey>()
        for fields in rows.dropFirst() {
            guard let day = isoDay(CSVReader.cell(fields, date)) else { continue }
            let mealLabel = CSVReader.cell(fields, meal)
            let foodName = CSVReader.cell(fields, name)
            let label = String((foodName.isEmpty ? (mealLabel.isEmpty ? "Food" : mealLabel) : foodName).prefix(180))
            items.append(MyFitnessPalImportItem(
                date: day, mealType: mealType(mealLabel), name: label,
                kcal: max(0, CSVReader.number(CSVReader.cell(fields, kcal))),
                protein: optional(fields, protein), carbs: optional(fields, carbs), fat: optional(fields, fat),
                saturatedFat: optional(fields, saturated), fiber: optional(fields, fiber), sugar: optional(fields, sugar),
                sodiumMg: optional(fields, sodium)))
            days.insert(day)
        }
        return MyFitnessPalParse(items: items, days: days.count, issue: items.isEmpty ? .noRows : nil)
    }

    /// `YYYY-MM-DD` (avec ou sans heure), ou `YYYY/MM/DD`.
    static func isoDay(_ text: String) -> DayKey? {
        let head = String(text.prefix(10)).replacingOccurrences(of: "/", with: "-")
        return DayKey(head)
    }

    static func mealType(_ label: String) -> String {
        let m = CSVReader.normalize(label)
        if m.contains("breakfast") || m.contains("petit dejeuner") || m.contains("matin") { return "breakfast" }
        if m.contains("lunch") || m.contains("dejeuner") || m.contains("midi") { return "lunch" }
        if m.contains("dinner") || m.contains("diner") || m.contains("souper") || m.contains("soir") { return "dinner" }
        return "snack"
    }
}

// MARK: Hevy

public struct HevyImportSet: Encodable, Equatable, Sendable {
    public var setIndex: Int
    public var setType: String
    public var reps: Int
    public var weightKg: Double
    public var distanceKm: Double
    public var durationSec: Int
    public var isWarmup: Bool
    public var isDropSet: Bool
    public var isFailure: Bool
    public var rpe: Double?
    public var intensityRpe: Double?
}

public struct HevyImportExercise: Encodable, Equatable, Sendable {
    public var name: String
    public var notes: String
    public var isSuperset: Bool
    public var supersetGroup: String?
    public var orderIndex: Int
    public var sets: [HevyImportSet]
}

public struct HevyImportSession: Encodable, Equatable, Sendable {
    public var name: String
    public var date: String
    public var startedAt: String?
    public var endedAt: String?
    public var notes: String
    public var exercises: [HevyImportExercise]
}

public struct HevyParse: Equatable, Sendable {
    public var sessions: [HevyImportSession]
    public var setCount: Int
    public var skipped: Int
    public var issue: HistoryImportIssue?

    /// Le corps de `POST /workouts/import` : `{"sessions":[…]}`.
    public func payload() throws -> Data {
        struct Body: Encodable { let sessions: [HevyImportSession] }
        return try JSONCoding.encoder.encode(Body(sessions: sessions))
    }
}

public enum HevyCSV {
    static let months = ["jan": 1, "feb": 2, "mar": 3, "apr": 4, "may": 5, "jun": 6,
                         "jul": 7, "aug": 8, "sep": 9, "oct": 10, "nov": 11, "dec": 12]
    static let poundsToKg = 0.453592

    /// « 22 Dec 2025, 08:00 » (ou ISO) → le jour et l'horodatage ISO (UTC, comme l'app web).
    public static func date(_ text: String) -> (day: DayKey, timestamp: String)? {
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        let parts = trimmed.replacingOccurrences(of: ",", with: " ").split(separator: " ").map(String.init)
        if parts.count >= 3, let d = Int(parts[0]), let year = Int(parts[2]),
           let month = months[String(parts[1].prefix(3)).lowercased()],
           let day = DayKey(String(format: "%04d-%02d-%02d", year, month, d)) {
            var h = 0, m = 0, s = 0
            if parts.count >= 4 {
                let time = parts[3].split(separator: ":").compactMap { Int($0) }
                if time.count >= 2 { h = time[0]; m = time[1] }
                if time.count >= 3 { s = time[2] }
            }
            return (day, String(format: "%04d-%02d-%02dT%02d:%02d:%02d.000Z", year, month, d, h, m, s))
        }
        if let day = DayKey(String(trimmed.prefix(10))) {
            return (day, trimmed.count > 10 ? trimmed : "\(day.rawValue)T00:00:00.000Z")
        }
        return nil
    }

    public static func parse(_ text: String) -> HevyParse {
        let rows = CSVReader.rows(text, delimiter: CSVReader.delimiter(of: text))
        guard rows.count >= 2 else { return HevyParse(sessions: [], setCount: 0, skipped: 0, issue: .empty) }
        let header = rows[0].map(CSVReader.normalize)
        let title = CSVReader.column(header, ["title", "workout name"])
        let start = CSVReader.column(header, ["start time", "start"])
        let end = CSVReader.column(header, ["end time", "end"])
        let description = CSVReader.column(header, ["description"])
        let exercise = CSVReader.column(header, ["exercise title", "exercise name", "exercise"])
        let superset = CSVReader.column(header, ["superset"])
        let exerciseNotes = CSVReader.column(header, ["exercise notes"])
        let setType = CSVReader.column(header, ["set type"])
        let weightKg = CSVReader.column(header, ["weight kg"])
        let weightLbs = CSVReader.column(header, ["weight lbs", "weight pounds"])
        let reps = CSVReader.column(header, ["reps", "rep count"])
        let distance = CSVReader.column(header, ["distance km", "distance"])
        let duration = CSVReader.column(header, ["duration seconds", "duration sec", "seconds"])
        let rpe = CSVReader.column(header, ["rpe"])
        guard exercise != nil, start != nil, reps != nil || weightKg != nil || weightLbs != nil || duration != nil else {
            return HevyParse(sessions: [], setCount: 0, skipped: 0, issue: .unrecognized)
        }

        var sessions: [HevyImportSession] = []
        var sessionIndex: [String: Int] = [:]
        var setCount = 0
        var skipped = 0
        for fields in rows.dropFirst() {
            let exerciseName = CSVReader.cell(fields, exercise)
            guard !exerciseName.isEmpty else { continue }
            let startRaw = CSVReader.cell(fields, start)
            guard let started = date(startRaw) else {
                skipped += 1
                continue
            }
            let name = CSVReader.cell(fields, title).isEmpty ? "Workout" : CSVReader.cell(fields, title)
            let key = "\(name)|\(startRaw)"
            let s: Int
            if let existing = sessionIndex[key] {
                s = existing
            } else {
                sessions.append(HevyImportSession(name: String(name.prefix(120)), date: started.day.rawValue,
                                                  startedAt: started.timestamp, endedAt: date(CSVReader.cell(fields, end))?.timestamp,
                                                  notes: String(CSVReader.cell(fields, description).prefix(2000)), exercises: []))
                s = sessions.count - 1
                sessionIndex[key] = s
            }
            let e: Int
            if let existing = sessions[s].exercises.firstIndex(where: { $0.name == String(exerciseName.prefix(120)) }) {
                e = existing
            } else {
                let group = CSVReader.cell(fields, superset)
                sessions[s].exercises.append(HevyImportExercise(
                    name: String(exerciseName.prefix(120)), notes: String(CSVReader.cell(fields, exerciseNotes).prefix(1000)),
                    isSuperset: !group.isEmpty, supersetGroup: group.isEmpty ? nil : group,
                    orderIndex: sessions[s].exercises.count, sets: []))
                e = sessions[s].exercises.count - 1
            }
            let typeText = CSVReader.normalize(CSVReader.cell(fields, setType))
            let kind: String = typeText.contains("warm") ? "warmup" : typeText.contains("drop") ? "drop"
                : typeText.contains("fail") ? "failure" : "normal"
            let repCount = reps == nil ? 0 : Int(max(0, CSVReader.number(CSVReader.cell(fields, reps))).rounded())
            var weight = 0.0
            if !CSVReader.cell(fields, weightKg).isEmpty {
                weight = max(0, CSVReader.number(CSVReader.cell(fields, weightKg)))
            } else if !CSVReader.cell(fields, weightLbs).isEmpty {
                weight = (max(0, CSVReader.number(CSVReader.cell(fields, weightLbs))) * poundsToKg * 1000).rounded() / 1000
            }
            let km = distance == nil ? 0 : max(0, CSVReader.number(CSVReader.cell(fields, distance)))
            let seconds = duration == nil ? 0 : Int(max(0, CSVReader.number(CSVReader.cell(fields, duration))).rounded())
            // Une série vide (ni répétitions, ni charge, ni durée, ni distance) n'est que du bruit.
            guard repCount > 0 || weight > 0 || seconds > 0 || km > 0 else { continue }
            let effort = rpe == nil ? 0 : CSVReader.number(CSVReader.cell(fields, rpe))
            sessions[s].exercises[e].sets.append(HevyImportSet(
                setIndex: sessions[s].exercises[e].sets.count + 1, setType: kind, reps: repCount, weightKg: weight,
                distanceKm: km, durationSec: seconds, isWarmup: kind == "warmup", isDropSet: kind == "drop",
                isFailure: kind == "failure", rpe: effort > 0 ? effort : nil, intensityRpe: effort > 0 ? effort : nil))
            setCount += 1
        }
        let kept = sessions.map { session -> HevyImportSession in
            var copy = session
            copy.exercises = session.exercises.filter { !$0.sets.isEmpty }
            return copy
        }.filter { !$0.exercises.isEmpty }
        guard !kept.isEmpty else { return HevyParse(sessions: [], setCount: 0, skipped: skipped, issue: .noRows) }
        return HevyParse(sessions: kept, setCount: setCount, skipped: skipped, issue: nil)
    }
}

// MARK: Modèle de l'écran

/// Lire un fichier, montrer ce qu'il contient, puis l'envoyer après confirmation. En ligne.
@MainActor
@Observable
public final class HistoryImportModel {
    public enum Source: String, CaseIterable, Sendable { case myFitnessPal, hevy }

    public enum State: Equatable, Sendable {
        case idle
        /// Lu, rien n'est encore envoyé : `count` lignes (repas ou séances) sur `days` jours.
        case ready(Source, count: Int, days: Int)
        case sending(Source)
        case done(Source, count: Int)
        case failed(HistoryImportIssue)
        case serverFailed(APIError)
    }

    public private(set) var state: State = .idle
    private var mfp: [MyFitnessPalImportItem] = []
    private var hevy: HevyParse?
    private var key = UUID().uuidString

    /// Plus gros fichier accepté.
    public nonisolated static let maxBytes = 20 * 1024 * 1024

    public init() {}

    public func read(_ data: Data, as source: Source) {
        key = UUID().uuidString
        mfp = []
        hevy = nil
        guard !data.isEmpty else { state = .failed(.empty); return }
        guard data.count <= Self.maxBytes else { state = .failed(.tooLarge); return }
        let text = String(decoding: data, as: UTF8.self)
        switch source {
        case .myFitnessPal:
            let parsed = MyFitnessPalCSV.parse(text)
            if let issue = parsed.issue { state = .failed(issue); return }
            mfp = parsed.items
            state = .ready(.myFitnessPal, count: parsed.items.count, days: parsed.days)
        case .hevy:
            let parsed = HevyCSV.parse(text)
            if let issue = parsed.issue { state = .failed(issue); return }
            hevy = parsed
            state = .ready(.hevy, count: parsed.sessions.count, days: Set(parsed.sessions.map(\.date)).count)
        }
    }

    /// Envoie ce qui a été lu (même clé si on relance : le serveur n'importe pas deux fois).
    public func send(using reader: CachingReader) async {
        guard case .ready(let source, let count, _) = state else { return }
        state = .sending(source)
        do {
            switch source {
            case .myFitnessPal:
                _ = try await reader.sendLive(try Endpoints.importMyFitnessPal(mfp, idempotencyKey: key))
            case .hevy:
                guard let hevy else {
                    state = .failed(.noRows)
                    return
                }
                _ = try await reader.sendLive(Endpoints.importWorkouts(json: try hevy.payload(), idempotencyKey: key))
            }
            state = .done(source, count: count)
            mfp = []
            hevy = nil
        } catch {
            state = .serverFailed(error.settingsAPIError)
        }
    }

    public func reset() {
        state = .idle
        mfp = []
        hevy = nil
    }
}
