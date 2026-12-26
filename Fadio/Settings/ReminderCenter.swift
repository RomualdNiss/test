import Foundation
import Observation
import UserNotifications
import FadioFeatures

extension DeviceProfileModel {
    /// Les réglages du compte connecté, relus à l'instant.
    static func current() -> DeviceProfileModel {
        DeviceProfileModel(store: UserDefaultsDeviceProfileStore(userID: AppModel.current?.userID))
    }
}

/// Programme les rappels sur l'iPhone (eau, repas, séance, pesée, bilans). Rien ne passe par le serveur : ils
/// arrivent même hors ligne. Tout est recalculé à chaque changement, pour ne pas rappeler ce qui est déjà fait.
@MainActor
@Observable
final class ReminderCenter {
    static let shared = ReminderCenter()

    enum Permission: Equatable {
        case unknown, notAsked, allowed, denied
    }

    private(set) var permission: Permission = .unknown
    @ObservationIgnored private var planning: Task<Void, Never>?

    func refreshPermission() async {
        switch await UNUserNotificationCenter.current().notificationSettings().authorizationStatus {
        case .notDetermined: permission = .notAsked
        case .denied: permission = .denied
        case .authorized, .provisional, .ephemeral: permission = .allowed
        @unknown default: permission = .unknown
        }
    }

    /// Pose la question d'iOS (une seule fois possible), puis programme les rappels choisis.
    func askPermission(model: AppModel) async {
        _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])
        await refreshPermission()
        schedule(model: model)
        RemotePushCenter.shared.refresh(model: model)
    }

    /// Reprogramme la semaine. Les demandes rapprochées (plusieurs réglages, plusieurs écrans) n'en font qu'une.
    func schedule(model: AppModel) {
        guard !model.isDemo, model.phase == .ready else { return }
        planning?.cancel()
        planning = Task {
            try? await Task.sleep(for: .milliseconds(800))
            guard !Task.isCancelled else { return }
            await plan(model: model)
        }
    }

    /// Plus aucun rappel de ce compte (déconnexion).
    func clear() {
        planning?.cancel()
        planning = nil
        Task { await Self.replace(with: []) }
    }

    /// De l'eau ajoutée depuis un widget, sans que l'app ait le temps de tout relire.
    func waterChanged(liters: Double?, goal: Double?, day: DayKey) {
        guard ReminderPlanner.hasDrunkEnough(liters: liters, goal: goal) else { return }
        let id = PlannedReminder(message: .water, day: day, minutes: 0).id
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: [id])
    }

    // MARK: Privé

    private func plan(model: AppModel) async {
        await refreshPermission()
        guard permission == .allowed, let context = model.context, let account = model.userID else { return }
        let device = DeviceProfileModel(store: UserDefaultsDeviceProfileStore(userID: account))
        // Tout est coupé : rien à calculer, on retire ce qui était prévu.
        guard device.notificationsOn else { return await Self.replace(with: []) }
        let facts = await Self.facts(context: context, isTraining: WorkoutCenter.shared.engine?.state != nil)
        // Déconnexion, ou demande plus récente, pendant la lecture.
        guard !Task.isCancelled, model.userID == account else { return }
        let zone = context.timeZone()
        let reminders = ReminderPlanner.plan(settings: device.activeReminders, vacation: device.vacation, facts: facts,
                                             now: context.now(), timeZone: zone)
        await Self.replace(with: reminders.compactMap { Self.request($0, timeZone: zone) })
    }

    private static func facts(context: FadioContext, isTraining: Bool) async -> ReminderFacts {
        let today = context.today
        async let day: Fresh<DaySummary>? = try? context.reader.fetch(Endpoints.day(today))
        async let meals: Fresh<LenientList<Meal>>? = try? context.reader.fetch(Endpoints.meals(on: today))
        async let entries: Fresh<LenientList<DayEntry>>? = try? context.reader.fetch(Endpoints.entries(from: today.adding(days: -7), to: today))
        async let workout = NextWorkoutLoader.load(context: context)
        let (summary, eaten, recent, next) = await (day, meals, entries, workout)
        let slots = Set((eaten?.value.items ?? []).filter { !$0.items.isEmpty }.compactMap(\.mealSlotKey))
        return ReminderFacts(
            today: today,
            waterLiters: summary?.value.entry?.water,
            waterGoalLiters: summary?.value.goals?.hydration,
            hasLunch: slots.contains("lunch"),
            hasDinner: slots.contains("dinner"),
            didWorkoutToday: next?.next.isDoneToday ?? false,
            workoutName: next?.next.name,
            lastWeighIn: (recent?.value.items ?? []).filter { ($0.weight ?? 0) > 0 }.compactMap(\.day).max(),
            isTraining: isTraining)
    }

    private static func replace(with requests: [UNNotificationRequest]) async {
        let center = UNUserNotificationCenter.current()
        let new = Set(requests.map(\.identifier))
        let old = await center.pendingNotificationRequests().map(\.identifier)
            .filter { $0.hasPrefix(PlannedReminder.idPrefix) && !new.contains($0) }
        center.removePendingNotificationRequests(withIdentifiers: old)
        for request in requests { try? await center.add(request) }
    }

    private static func request(_ reminder: PlannedReminder, timeZone: TimeZone) -> UNNotificationRequest? {
        guard let date = reminder.fireDate(in: timeZone) else { return nil }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        var components = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: date)
        components.timeZone = timeZone
        let content = UNMutableNotificationContent()
        let copy = text(reminder.message)
        content.title = copy.title
        content.body = copy.body
        content.sound = .default
        content.threadIdentifier = "reminders"
        content.userInfo = [NotificationLink.key: reminder.link.url.absoluteString]
        return UNNotificationRequest(identifier: reminder.id, content: content,
                                     trigger: UNCalendarNotificationTrigger(dateMatching: components, repeats: false))
    }

    private static func text(_ message: PlannedReminder.Message) -> (title: String, body: String) {
        switch message {
        case .water: return (String(localized: "reminder.water.title"), String(localized: "reminder.water.body"))
        case .lunch: return (String(localized: "reminder.lunch.title"), String(localized: "reminder.meal.body"))
        case .dinner: return (String(localized: "reminder.dinner.title"), String(localized: "reminder.meal.body"))
        case .weighIn: return (String(localized: "reminder.weighIn.title"), String(localized: "reminder.weighIn.body"))
        case .workout(let name):
            let body = name.map { String(localized: "reminder.workout.body.named \($0)") } ?? String(localized: "reminder.workout.body")
            return (String(localized: "reminder.workout.title"), body)
        case .evening: return (String(localized: "reminder.evening.title"), String(localized: "reminder.evening.body"))
        case .weeklyReport: return (String(localized: "reminder.weekly.title"), String(localized: "reminder.weekly.body"))
        }
    }
}
