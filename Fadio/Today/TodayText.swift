import SwiftUI
import FadioFeatures

/// Les textes du domaine qui dépendent d'une valeur (toujours formatée avant d'entrer dans une clé).
enum TodayText {
    /// Le nom d'un moment de repas : celui choisi par l'utilisateur, sinon le nom traduit des moments connus.
    static func slotName(_ key: String, label: String?) -> String {
        if let label, !label.isEmpty { return label }
        switch key {
        case "breakfast": return String(localized: "today.slot.breakfast")
        case "lunch": return String(localized: "today.slot.lunch")
        case "dinner": return String(localized: "today.slot.dinner")
        case "snack", "afternoon_snack", "collation": return String(localized: "today.slot.snack")
        default: return key.replacingOccurrences(of: "_", with: " ").capitalized
        }
    }

    static func kcal(_ value: Double) -> String {
        String(localized: "today.unit.kcal \(Format.whole(value))")
    }

    static func steps(_ value: Double) -> String {
        String(localized: "today.unit.steps \(Format.whole(value))")
    }

    static func hours(_ value: Double) -> String {
        let text = value.formatted(.number.precision(.fractionLength(0...1)))
        return String(localized: "today.unit.hours \(text)")
    }

    /// Ce que la barre va faire, en clair.
    static func intent(_ intent: BarIntent) -> String {
        switch intent {
        case .water(let liters): return String(localized: "bar.intent.water \(Format.liters(liters))")
        case .weight(let kg): return String(localized: "bar.intent.weight \(Format.kg(kg))")
        case .steps(let steps): return String(localized: "bar.intent.steps \(Format.whole(Double(steps)))")
        case .startWorkout: return String(localized: "bar.intent.workout")
        case .startProgramDay(let day): return String(localized: "bar.intent.program \(day.name)")
        case .choose: return String(localized: "bar.intent.choose")
        case .food(let query): return String(localized: "bar.intent.food \(query)")
        case .empty: return ""
        }
    }

    /// L'accusé après envoi.
    static func sent(_ intent: BarIntent) -> String {
        switch intent {
        case .water(let liters): return String(localized: "bar.sent.water \(Format.liters(liters))")
        case .weight(let kg): return String(localized: "bar.sent.weight \(Format.kg(kg))")
        case .steps(let steps): return String(localized: "bar.sent.steps \(Format.whole(Double(steps)))")
        default: return ""
        }
    }

    static func suggestion(_ suggestion: BarSuggestion, slotLabel: (String) -> String?) -> String {
        switch suggestion {
        case .logMeal(let slot): return slotName(slot, label: slotLabel(slot))
        case .water(let liters): return String(localized: "bar.suggest.water \(Format.liters(liters))")
        case .weighIn: return String(localized: "bar.suggest.weighIn")
        case .startPlanned(_, let name):
            return name.map { String(localized: "bar.suggest.startNamed \($0)") } ?? String(localized: "bar.suggest.start")
        case .resume: return String(localized: "bar.suggest.resume")
        case .camera: return String(localized: "bar.suggest.camera")
        }
    }

    static func suggestionSymbol(_ suggestion: BarSuggestion) -> String {
        switch suggestion {
        case .logMeal: return "fork.knife"
        case .water: return "drop.fill"
        case .weighIn: return "scalemass"
        case .startPlanned: return "figure.strengthtraining.traditional"
        case .resume: return "play.fill"
        case .camera: return "camera"
        }
    }

    static func intentSymbol(_ intent: BarIntent) -> String {
        switch intent {
        case .water: return "drop.fill"
        case .weight: return "scalemass"
        case .steps: return "figure.walk"
        case .startWorkout, .startProgramDay: return "figure.strengthtraining.traditional"
        case .food: return "magnifyingglass"
        case .choose: return "questionmark.circle"
        case .empty: return "sparkles"
        }
    }

    /// La date d'un jour, en clair (« jeudi 17 décembre »).
    static func dayTitle(_ day: DayKey, context: FadioContext) -> String {
        if day == context.today { return String(localized: "today.title.today") }
        if day == context.today.adding(days: -1) { return String(localized: "today.title.yesterday") }
        return format(day, context: context, .dateTime.weekday(.wide).day().month(.wide))
    }

    static func shortDay(_ day: DayKey, context: FadioContext) -> String {
        format(day, context: context, .dateTime.weekday(.abbreviated).day())
    }

    /// Affiche un jour dans le fuseau du profil : minuit à Paris ne doit pas devenir « la veille »
    /// sur un iPhone réglé sur un autre fuseau.
    static func format(_ day: DayKey, context: FadioContext, _ style: Date.FormatStyle) -> String {
        var style = style
        style.timeZone = context.timeZone()
        return context.startOfDay(day).formatted(style)
    }
}
