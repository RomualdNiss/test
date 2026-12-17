import Foundation
import Observation

/// Les préférences simples de l'écran Réglages (unités, format de date, objectif d'eau).
/// Ce sont des gestes : ils passent par la file (hors ligne compris) et s'affichent tout de suite.
@MainActor
@Observable
public final class PreferencesModel {
    public static let hydrationRange: ClosedRange<Double> = 0.5...6
    public static let hydrationStep = 0.25

    public private(set) var hydration: Loadable<HydrationGoal> = .idle
    /// La valeur montrée (optimiste), en litres.
    public private(set) var hydrationLiters: Double?
    public private(set) var units: MeasurementUnits
    public private(set) var dateFormat: DateFormatPreference?
    public private(set) var lastError: APIError?

    public init(profile: UserProfile?) {
        units = profile?.unitsValue ?? .metric
        dateFormat = profile?.dateFormatValue
    }

    public func load(using reader: CachingReader) async {
        hydration.startLoading()
        hydration = await reader.load(Endpoints.hydrationGoal(), previous: hydration)
        if let goal = hydration.value?.goal { hydrationLiters = goal }
    }

    /// Le profil a été rechargé : on suit ce qu'il dit.
    public func profileChanged(_ profile: UserProfile?) {
        guard let profile else { return }
        units = profile.unitsValue
        dateFormat = profile.dateFormatValue
    }

    /// Arrondit à 250 ml et borne l'objectif d'eau.
    public static func clampedHydration(_ liters: Double) -> Double {
        let rounded = (liters / hydrationStep).rounded() * hydrationStep
        return min(max(rounded, hydrationRange.lowerBound), hydrationRange.upperBound)
    }

    public func setHydration(_ liters: Double, writer: any WriteQueueing) async {
        let value = Self.clampedHydration(liters)
        guard value != hydrationLiters else { return }
        let previous = hydrationLiters
        hydrationLiters = value
        do {
            try await writer.enqueue(Endpoints.setHydrationGoal(liters: value), label: "settings.queue.hydration")
            lastError = nil
        } catch {
            hydrationLiters = previous
            lastError = error.settingsAPIError
        }
    }

    public func setUnits(_ value: MeasurementUnits, writer: any WriteQueueing) async {
        guard value != units else { return }
        let previous = units
        units = value
        do {
            try await writer.enqueue(Endpoints.updateMe(ProfilePatch(units: value)), label: "settings.queue.units")
            lastError = nil
        } catch {
            units = previous
            lastError = error.settingsAPIError
        }
    }

    public func setDateFormat(_ value: DateFormatPreference, writer: any WriteQueueing) async {
        guard value != dateFormat else { return }
        let previous = dateFormat
        dateFormat = value
        do {
            try await writer.enqueue(Endpoints.updateMe(ProfilePatch(dateFormat: value)), label: "settings.queue.dateFormat")
            lastError = nil
        } catch {
            dateFormat = previous
            lastError = error.settingsAPIError
        }
    }
}
