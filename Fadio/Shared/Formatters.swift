import Foundation

/// Formats des nombres affichés. L'unité reste celle de l'API (kg, cm, g, L) : la conversion
/// impériale viendra avec le réglage `units` du profil, pas avec la région de l'iPhone.
enum Format {
    static func kg(_ value: Double) -> String {
        Measurement(value: value, unit: UnitMass.kilograms)
            .formatted(.measurement(width: .abbreviated, usage: .asProvided, numberFormatStyle: .number.precision(.fractionLength(0...1))))
    }

    /// Une charge de salle, au quart de kilo : « 1,25 kg » (les disques), jamais « 1,2 kg ».
    static func load(_ value: Double) -> String {
        Measurement(value: value, unit: UnitMass.kilograms)
            .formatted(.measurement(width: .abbreviated, usage: .asProvided, numberFormatStyle: .number.precision(.fractionLength(0...2))))
    }

    /// Un rythme au quart de kilo : « 0,25 kg », que `kg` arrondirait au dixième.
    static func weeklyKg(_ value: Double) -> String { load(value) }

    static func cm(_ value: Double) -> String {
        Measurement(value: value, unit: UnitLength.centimeters)
            .formatted(.measurement(width: .abbreviated, usage: .asProvided, numberFormatStyle: .number.precision(.fractionLength(0))))
    }

    static func grams(_ value: Double) -> String {
        Measurement(value: value, unit: UnitMass.grams)
            .formatted(.measurement(width: .abbreviated, usage: .asProvided, numberFormatStyle: .number.precision(.fractionLength(0))))
    }

    static func milliliters(_ value: Double) -> String {
        Measurement(value: value, unit: UnitVolume.milliliters)
            .formatted(.measurement(width: .abbreviated, usage: .asProvided, numberFormatStyle: .number.precision(.fractionLength(0))))
    }

    static func liters(_ value: Double) -> String {
        Measurement(value: value, unit: UnitVolume.liters)
            .formatted(.measurement(width: .abbreviated, usage: .asProvided, numberFormatStyle: .number.precision(.fractionLength(0...2))))
    }

    static func whole(_ value: Double) -> String {
        value.formatted(.number.precision(.fractionLength(0)))
    }
}
