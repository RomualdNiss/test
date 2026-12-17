import SwiftUI
import FadioFeatures

/// Le fil de la journée : repas, séances, eau, poids, pas, sommeil.
struct DayFeedSection: View {
    @Environment(TodayModel.self) private var today
    @Environment(AppRouter.self) private var router

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("today.feed.title")
                .font(.title3.weight(.bold))
                .accessibilityAddTraits(.isHeader)
            if today.meals.value == nil, let error = today.meals.error, !error.isTemporary {
                Text(verbatim: error.userMessage)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            let items = today.feed
            if items.isEmpty {
                Text("today.feed.empty")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .padding(.vertical, 8)
            } else {
                VStack(spacing: 0) {
                    ForEach(items) { item in
                        if isActionable(item) {
                            Button {
                                open(item)
                            } label: {
                                FeedRow(item: item)
                            }
                            .buttonStyle(.plain)
                        } else {
                            // Une simple valeur (les pas) : pas un bouton grisé.
                            FeedRow(item: item)
                        }
                        if item.id != items.last?.id {
                            Divider().padding(.leading, 56)
                        }
                    }
                }
                .background(Color("Surface"), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            }
        }
    }

    private func isActionable(_ item: DayFeedItem) -> Bool {
        if case .steps = item { return false }
        return true
    }

    private func open(_ item: DayFeedItem) {
        let day = today.day
        switch item {
        case .meal(let id, _, _, _, _):
            router.present(.nutrition(.editMeal(day: day, mealId: id)))
        case .emptySlot(let slot):
            router.present(.nutrition(.logMeal(day: day, slotKey: slot, query: nil)))
        case .workout(let id, _, let status, _):
            switch status.flatMap(WorkoutStatus.init(rawValue:)) {
            case .inProgress: router.startWorkout(.resume(sessionId: id))
            case .planned where today.isToday: router.startWorkout(.planned(sessionId: id))
            default: router.present(.workout(.session(id: id)))
            }
        case .water:
            router.present(.today(.water(day: day)))
        case .weight:
            router.present(.today(.weight(day: day)))
        case .sleep:
            router.present(.today(.recovery(day: day)))
        case .steps:
            break
        }
    }
}

private struct FeedRow: View {
    let item: DayFeedItem
    @Environment(TodayModel.self) private var today

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: symbol)
                .font(.body.weight(.semibold))
                .foregroundStyle(tint)
                .frame(width: 32, height: 32)
                .background(tint.opacity(0.15), in: Circle())
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: title)
                    .font(.body.weight(.semibold))
                    .foregroundStyle(isPlaceholder ? Color.secondary : Color.primary)
                if let subtitle {
                    Text(verbatim: subtitle)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 8)
            if let trailing {
                Text(verbatim: trailing)
                    .font(.subheadline.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
            if isPlaceholder {
                Image(systemName: "plus.circle")
                    .foregroundStyle(Color.accentColor)
                    .accessibilityHidden(true)
            }
        }
        .padding(.horizontal, 12)
        .frame(minHeight: 56)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityHint(isPlaceholder ? Text("today.feed.addHint") : Text(verbatim: ""))
    }

    private var isPlaceholder: Bool {
        if case .emptySlot = item { return true }
        return false
    }

    private var symbol: String {
        switch item {
        case .meal, .emptySlot: return "fork.knife"
        case .workout: return "figure.strengthtraining.traditional"
        case .water: return "drop.fill"
        case .weight: return "scalemass"
        case .steps: return "figure.walk"
        case .sleep: return "bed.double.fill"
        }
    }

    private var tint: Color {
        switch item {
        case .water: return Color("Sky")
        case .workout: return Color("Coral")
        case .steps, .sleep: return Color("Success")
        default: return Color.accentColor
        }
    }

    private var title: String {
        switch item {
        case .meal(_, let slot, let name, _, _):
            return name ?? slot.map { TodayText.slotName($0, label: today.label(forSlot: $0)) } ?? String(localized: "today.feed.meal")
        case .emptySlot(let slot):
            return TodayText.slotName(slot, label: today.label(forSlot: slot))
        case .workout(_, let name, _, _):
            return name ?? String(localized: "today.feed.workout")
        case .water: return String(localized: "home.water.title")
        case .weight: return String(localized: "today.feed.weight")
        case .steps: return String(localized: "today.feed.steps")
        case .sleep: return String(localized: "today.feed.sleep")
        }
    }

    private var subtitle: String? {
        switch item {
        case .meal(_, let slot, let name, _, let count):
            let countText = String(localized: "today.feed.meal.items \(count)")
            // Le créneau n'est rappelé que si le repas porte un autre nom (« Bowl poulet » · Déjeuner).
            if let name, let slot {
                let slotName = TodayText.slotName(slot, label: today.label(forSlot: slot))
                if name.compare(slotName, options: [.caseInsensitive, .diacriticInsensitive]) != .orderedSame {
                    return "\(slotName) · \(countText)"
                }
            }
            return countText
        case .emptySlot: return String(localized: "today.feed.emptySlot")
        case .workout(_, _, let status, let duration):
            let state: String
            switch status.flatMap(WorkoutStatus.init(rawValue:)) {
            case .planned: state = String(localized: "today.feed.workout.planned")
            case .inProgress: state = String(localized: "today.feed.workout.inProgress")
            case .completed: state = String(localized: "today.feed.workout.completed")
            case .cancelled: state = String(localized: "today.feed.workout.cancelled")
            case nil: state = ""
            }
            if let duration, duration > 0 {
                let minutes = Duration.seconds(duration).formatted(.units(allowed: [.hours, .minutes], width: .abbreviated))
                return state.isEmpty ? minutes : "\(state) · \(minutes)"
            }
            return state.isEmpty ? nil : state
        case .water(_, let goal):
            return goal.map { String(localized: "today.feed.water.goal \(Format.liters($0))") }
        case .steps(_, let goal):
            return goal.map { String(localized: "today.feed.steps.goal \(Format.whole($0))") }
        default: return nil
        }
    }

    private var trailing: String? {
        switch item {
        case .meal(_, _, _, let kcal, _): return kcal.map(TodayText.kcal)
        case .water(let liters, _): return Format.liters(liters)
        case .weight(let kg): return Format.kg(kg)
        case .steps(let steps, _): return TodayText.steps(steps)
        case .sleep(let hours): return TodayText.hours(hours)
        default: return nil
        }
    }
}
