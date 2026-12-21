import Foundation
import Observation

/// L'édition du profil (identité, corps, visibilité, fuseau, unités). Enregistrement en ligne : les erreurs
/// de champ du serveur s'affichent sous le bon contrôle. Seuls les champs modifiés partent.
@MainActor
@Observable
public final class ProfileEditorModel {
    /// Ce que montre le formulaire.
    public struct Form: Equatable, Sendable {
        public var displayName = ""
        public var firstName = ""
        public var lastName = ""
        public var username = ""
        public var bio = ""
        public var sex: Sex?
        public var birthDate: DayKey?
        public var heightCm: Double?
        public var currentWeightKg: Double?
        public var bodyFatPercent: Double?
        public var activityLevel: ActivityLevel?
        public var trainingDaysPerWeek: Int?
        public var socialVisibility: SocialVisibility?
        public var timezone = ""
        public var units: MeasurementUnits = .metric
        public var dateFormat: DateFormatPreference?

        public init() {}
    }

    /// Un champ du formulaire (son nom est celui de l'API, pour relier les erreurs du serveur).
    public enum Field: String, CaseIterable, Sendable {
        case displayName, firstName, lastName, username, bio, sex, birthDate, heightCm, currentWeightKg
        case bodyFatPercent, activityLevel, trainingDaysPerWeek, socialVisibility, timezone, units, dateFormat
    }

    /// Un problème repéré avant l'envoi.
    public enum Issue: String, Equatable, Sendable {
        case tooLong
        case invalidUsername
        case outOfRange
        case unknownTimeZone
    }

    public enum SaveOutcome: Equatable, Sendable {
        case saved
        case nothingToSave
        case failed
    }

    public static let heightRange: ClosedRange<Double> = 100...250
    public static let weightRange: ClosedRange<Double> = 30...300
    public static let bodyFatRange: ClosedRange<Double> = 3...70
    public static let trainingDaysRange: ClosedRange<Int> = 0...7
    public static let maxNameLength = 60
    public static let maxBioLength = 280

    public private(set) var original: Form
    public var form: Form
    /// Vrai quand le poids suit la dernière pesée du journal : il ne s'écrit pas par le profil.
    public let weightFollowsJournal: Bool
    public private(set) var isSaving = false
    public private(set) var serverErrors = ServerFormErrors()
    /// Vrai après un enregistrement qui a touché le corps : le plan a été invité à suivre.
    public private(set) var planRefreshed = false

    public init(profile: UserProfile) {
        var form = Form()
        form.displayName = profile.displayName ?? ""
        form.firstName = profile.firstName ?? ""
        form.lastName = profile.lastName ?? ""
        form.username = profile.username ?? ""
        form.bio = profile.bio ?? ""
        form.sex = profile.sexValue == .unknown ? nil : profile.sexValue
        form.birthDate = profile.birthDay
        form.heightCm = profile.heightCm
        // Pas de « 0 kg » dans le champ : vide tant qu'aucun poids n'est connu.
        form.currentWeightKg = MeasuredValues.present(profile.currentWeightKg)
        form.bodyFatPercent = profile.bodyFatPercent
        form.activityLevel = profile.activityLevelValue
        form.trainingDaysPerWeek = profile.trainingDaysPerWeek
        form.socialVisibility = profile.socialVisibilityValue
        form.timezone = profile.timezone ?? profile.timeZone.identifier
        form.units = profile.unitsValue
        form.dateFormat = profile.dateFormatValue
        original = form
        self.form = form
        weightFollowsJournal = profile.weightFollowsJournal
    }

    // MARK: Validation

    /// Les problèmes du formulaire, champ par champ (avant tout envoi).
    public var issues: [Field: Issue] {
        var issues: [Field: Issue] = [:]
        let f = form
        for (field, text) in [(Field.displayName, f.displayName), (.firstName, f.firstName), (.lastName, f.lastName)]
        where text.count > Self.maxNameLength {
            issues[field] = .tooLong
        }
        if f.bio.count > Self.maxBioLength { issues[.bio] = .tooLong }
        if !f.username.isEmpty, !Self.isValidUsername(f.username) { issues[.username] = .invalidUsername }
        if let height = f.heightCm, !Self.heightRange.contains(height) { issues[.heightCm] = .outOfRange }
        if !weightFollowsJournal, let weight = f.currentWeightKg, !Self.weightRange.contains(weight) {
            issues[.currentWeightKg] = .outOfRange
        }
        if let fat = f.bodyFatPercent, !Self.bodyFatRange.contains(fat) { issues[.bodyFatPercent] = .outOfRange }
        if let days = f.trainingDaysPerWeek, !Self.trainingDaysRange.contains(days) { issues[.trainingDaysPerWeek] = .outOfRange }
        if TimeZone(identifier: f.timezone) == nil { issues[.timezone] = .unknownTimeZone }
        return issues
    }

    /// 3 à 30 caractères : lettres, chiffres, `_`, `.` ou `-`.
    public static func isValidUsername(_ name: String) -> Bool {
        guard (3...30).contains(name.count) else { return false }
        return name.unicodeScalars.allSatisfy { scalar in
            (scalar.isASCII && CharacterSet.alphanumerics.contains(scalar)) || "_.-".unicodeScalars.contains(scalar)
        }
    }

    /// L'erreur du serveur pour un champ, s'il y en a une.
    public func serverError(for field: Field) -> String? { serverErrors.byField[field.rawValue] }

    // MARK: Patch

    /// Ce qui a changé, et seulement ça.
    public var patch: ProfilePatch {
        var patch = ProfilePatch()
        let f = form, o = original
        func trimmed(_ s: String) -> String { s.trimmingCharacters(in: .whitespacesAndNewlines) }
        if trimmed(f.displayName) != trimmed(o.displayName) { patch.displayName = trimmed(f.displayName) }
        if trimmed(f.firstName) != trimmed(o.firstName) { patch.firstName = trimmed(f.firstName) }
        if trimmed(f.lastName) != trimmed(o.lastName) { patch.lastName = trimmed(f.lastName) }
        if trimmed(f.username) != trimmed(o.username) { patch.username = trimmed(f.username) }
        if trimmed(f.bio) != trimmed(o.bio) { patch.bio = trimmed(f.bio) }
        if f.sex != o.sex { patch.sex = f.sex }
        if f.birthDate != o.birthDate { patch.birthDate = f.birthDate }
        if let height = f.heightCm, !height.settingsRoughlyEquals(o.heightCm) { patch.heightCm = height }
        if !weightFollowsJournal, let weight = f.currentWeightKg, !weight.settingsRoughlyEquals(o.currentWeightKg) {
            patch.currentWeightKg = weight
        }
        if let fat = f.bodyFatPercent, !fat.settingsRoughlyEquals(o.bodyFatPercent) { patch.bodyFatPercent = fat }
        if f.activityLevel != o.activityLevel { patch.activityLevel = f.activityLevel }
        if f.trainingDaysPerWeek != o.trainingDaysPerWeek { patch.trainingDaysPerWeek = f.trainingDaysPerWeek }
        if f.socialVisibility != o.socialVisibility { patch.socialVisibility = f.socialVisibility }
        if f.timezone != o.timezone { patch.timezone = f.timezone }
        if f.units != o.units { patch.units = f.units }
        if f.dateFormat != o.dateFormat { patch.dateFormat = f.dateFormat }
        return patch
    }

    public var hasChanges: Bool { !patch.isEmpty }

    /// Vrai si le changement touche ce qui fixe la dépense (le plan doit suivre).
    public var touchesBody: Bool {
        let p = patch
        return p.sex != nil || p.birthDate != nil || p.heightCm != nil || p.currentWeightKg != nil
            || p.bodyFatPercent != nil || p.activityLevel != nil || p.trainingDaysPerWeek != nil
    }

    public var canSave: Bool { hasChanges && issues.isEmpty && !isSaving }

    // MARK: Enregistrement

    /// Enregistre en ligne. Si le corps a changé, demande au plan de suivre (`/goal-plan/refresh`).
    @discardableResult
    public func save(using reader: CachingReader) async -> SaveOutcome {
        guard hasChanges else { return .nothingToSave }
        guard issues.isEmpty else { return .failed }
        isSaving = true
        serverErrors = ServerFormErrors()
        defer { isSaving = false }
        let refreshPlan = touchesBody
        do {
            _ = try await reader.sendLive(Endpoints.updateMe(patch))
            original = form
            if refreshPlan {
                // Le profil est déjà enregistré : un échec ici ne doit pas annuler l'enregistrement.
                planRefreshed = (try? await reader.sendLive(Endpoints.refreshGoalPlan())) != nil
            }
            return .saved
        } catch {
            serverErrors = ServerFormErrors(error.settingsAPIError)
            return .failed
        }
    }

    /// Annule les modifications.
    public func revert() {
        form = original
        serverErrors = ServerFormErrors()
    }
}
