import Foundation

/// Les mesures absentes hors de l'écran Aujourd'hui (Semaine, widgets, profil, projection du poids).
/// La base garde 0 pour « rien de mesuré » (pas de pesée, pas de pas synchronisés) : un zéro n'est pas une valeur,
/// il ne s'affiche jamais (« — » à la place) et ne compte pas dans une moyenne.
public enum MeasuredValues {
    /// La valeur si elle a vraiment été mesurée (finie et > 0), sinon nil.
    public static func present(_ value: Double?) -> Double? {
        guard let value, value.isFinite, value > 0 else { return nil }
        return value
    }

    /// L'âge, en jours, d'une valeur prise le jour `day`, vu depuis `today` (0 si elle est du jour, ou datée après).
    public static func ageDays(of day: DayKey, today: DayKey) -> Int {
        max(TodayDays.between(day, today), 0)
    }
}
