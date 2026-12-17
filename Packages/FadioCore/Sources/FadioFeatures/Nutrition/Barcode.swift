import Foundation

/// Les codes-barres alimentaires (EAN-8, EAN-13, UPC-A, UPC-E) et leur clé de contrôle.
public enum Barcode {
    /// Le code nettoyé (chiffres seulement) s'il est valide, sinon nil.
    public static func normalized(_ raw: String) -> String? {
        let digits = raw.filter(\.isASCII).filter(\.isNumber)
        guard digits.count == raw.trimmingCharacters(in: .whitespaces).count else { return nil }
        switch digits.count {
        case 8, 12, 13, 14:
            return hasValidCheckDigit(digits) ? digits : nil
        case 6:
            // UPC-E sans système ni clé : on le garde tel quel (pas de clé à vérifier).
            return digits
        default:
            return nil
        }
    }

    /// Clé GTIN (modulo 10, poids 3 et 1 en partant de la droite, clé exclue).
    static func hasValidCheckDigit(_ digits: String) -> Bool {
        let values = digits.compactMap(\.wholeNumberValue)
        guard values.count == digits.count, let check = values.last else { return false }
        var sum = 0
        for (offset, value) in values.dropLast().reversed().enumerated() {
            sum += value * (offset.isMultiple(of: 2) ? 3 : 1)
        }
        return (10 - sum % 10) % 10 == check
    }
}

/// Ce que fait le viseur d'une lecture : la caméra lit le même code plusieurs fois par seconde.
public struct BarcodeScanFilter: Sendable {
    /// Délai pendant lequel un même code est ignoré.
    public var cooldown: TimeInterval
    private var lastCode: String?
    private var lastAt: Date?
    /// Vrai pendant qu'un code est traité (recherche en cours) : les autres lectures sont ignorées.
    public private(set) var isBusy = false

    public init(cooldown: TimeInterval = 3) {
        self.cooldown = cooldown
    }

    /// Le code à traiter, ou nil s'il faut ignorer cette lecture.
    public mutating func accept(_ raw: String, at date: Date) -> String? {
        guard !isBusy, let code = Barcode.normalized(raw) else { return nil }
        if code == lastCode, let lastAt, date.timeIntervalSince(lastAt) < cooldown { return nil }
        lastCode = code
        lastAt = date
        isBusy = true
        return code
    }

    /// Le traitement est fini : le viseur peut lire à nouveau (le même code reste ignoré un moment).
    public mutating func finish(at date: Date) {
        isBusy = false
        lastAt = date
    }

    /// Oublie le dernier code (l'utilisateur veut relire le même produit).
    public mutating func reset() {
        isBusy = false
        lastCode = nil
        lastAt = nil
    }
}
