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
        case "", "meal": return String(localized: "nutrition.log.slot")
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
        case .sleep, .startFast, .endFast, .usualMeal: return line(intent)
        case .empty: return ""
        }
    }

    /// Une ligne de « Fadio va noter » : « Pesée : 82 kg », « Eau : 500 ml ».
    static func line(_ intent: BarIntent) -> String {
        switch intent {
        case .water(let liters): return String(localized: "bar.line.water \(volume(liters))")
        case .weight(let kg): return String(localized: "bar.line.weight \(Format.kg(kg))")
        case .steps(let count): return String(localized: "bar.line.steps \(Format.whole(Double(count)))")
        case .sleep(let hours): return String(localized: "bar.line.sleep \(sleepDuration(hours))")
        case .startFast: return String(localized: "bar.line.startFast")
        case .endFast: return String(localized: "bar.line.endFast")
        case .usualMeal(_, let name, _): return name
        case .startWorkout, .startProgramDay, .choose, .food, .empty: return TodayText.intent(intent)
        }
    }

    /// « 500 ml » sous le litre, « 1,5 l » au-dessus.
    static func volume(_ liters: Double) -> String {
        liters < 1 ? Format.milliliters(liters * 1000) : Format.liters(liters)
    }

    /// Tout ce qui vient de partir, en une phrase.
    static func sent(_ action: BarPendingAction) -> String {
        action.lines.count > 1 ? String(localized: "bar.sent.several \(action.lines.count)") : sent(action.intent)
    }

    /// L'accusé après envoi.
    static func sent(_ intent: BarIntent) -> String {
        switch intent {
        case .water(let liters): return String(localized: "bar.sent.water \(Format.liters(liters))")
        case .weight(let kg): return String(localized: "bar.sent.weight \(Format.kg(kg))")
        case .steps(let steps): return String(localized: "bar.sent.steps \(Format.whole(Double(steps)))")
        case .sleep(let hours): return String(localized: "bar.sent.sleep \(sleepDuration(hours))")
        case .startFast: return String(localized: "bar.sent.startFast")
        case .endFast: return String(localized: "bar.sent.endFast")
        case .usualMeal: return String(localized: "bar.sent.usualMeal")
        case .startWorkout, .startProgramDay, .choose, .food, .empty: return ""
        }
    }

    static func intentSymbol(_ intent: BarIntent) -> String {
        switch intent {
        case .water: return "drop.fill"
        case .weight: return "scalemass"
        case .steps: return "figure.walk"
        case .startWorkout, .startProgramDay: return "figure.strengthtraining.traditional"
        case .sleep: return "bed.double.fill"
        case .startFast, .endFast: return "timer"
        case .food, .usualMeal: return "fork.knife"
        case .choose: return "questionmark.circle"
        case .empty: return "square.and.pencil"
        }
    }

    static func intentColor(_ intent: BarIntent) -> Color {
        switch intent {
        case .water, .sleep: return .fadioSky
        case .food, .usualMeal, .startWorkout, .startProgramDay: return .fadioCoral
        case .steps: return .fadioSuccess
        case .weight, .startFast, .endFast, .choose, .empty: return .fadioViolet
        }
    }

    /// « Hier soir, vendredi 25 » : ce qui a été dit en violet, puis la date pour vérifier.
    static func lineDay(_ line: BarLine, context: FadioContext) -> AttributedString {
        guard line.day != context.today else { return AttributedString(String(localized: "today.title.today")) }
        let isYesterday = line.day == context.today.adding(days: -1)
        var said = isYesterday ? String(localized: "today.title.yesterday")
            : format(line.day, context: context, .dateTime.weekday(.wide)).localizedCapitalized
        if let moment = line.moment { said += " " + momentName(moment) }
        var result = AttributedString(said)
        result.swiftUI.foregroundColor = Color.fadioVioletText
        let date = isYesterday ? format(line.day, context: context, .dateTime.weekday(.wide).day())
            : format(line.day, context: context, .dateTime.day().month(.wide))
        return result + AttributedString(", " + date)
    }

    private static func momentName(_ moment: BarMoment) -> String {
        switch moment {
        case .morning: return String(localized: "bar.moment.morning")
        case .noon: return String(localized: "bar.moment.noon")
        case .evening: return String(localized: "bar.moment.evening")
        }
    }

    /// Un jour passé, court : « hier », « lundi », « 14 déc. ».
    static func pastDay(_ day: DayKey, context: FadioContext) -> String {
        if day == context.today { return String(localized: "today.title.today").localizedLowercase }
        if day == context.today.adding(days: -1) { return String(localized: "today.title.yesterday").localizedLowercase }
        if day < context.today, day > context.today.adding(days: -7) { return format(day, context: context, .dateTime.weekday(.wide)) }
        return format(day, context: context, .dateTime.day().month(.abbreviated))
    }

    /// La date d'un jour, en clair (« jeudi 17 décembre »).
    static func dayTitle(_ day: DayKey, context: FadioContext) -> String {
        if day == context.today { return String(localized: "today.title.today") }
        if day == context.today.adding(days: -1) { return String(localized: "today.title.yesterday") }
        return format(day, context: context, .dateTime.weekday(.wide).day().month(.wide))
    }

    /// « 14 déc. – 20 déc. »
    @MainActor
    static func weekRange(_ model: WeekModel) -> String {
        let start = format(model.weekStart, context: model.context, .dateTime.day().month(.abbreviated))
        let end = format(model.weekEnd, context: model.context, .dateTime.day().month(.abbreviated))
        return "\(start) – \(end)"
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

// MARK: - Refonte : mascotte, salutations, objectifs du jour

extension TodayMascotPose {
    /// L'image de la mascotte pour cette pose (direction artistique, « usage par pose »).
    var mascot: MascotPose {
        switch self {
        case .hello: return .hello
        case .letsGo: return .letsgo
        case .keepGoing: return .thumbs
        case .hydrate: return .hydrate
        case .celebrate: return .celebrate
        case .insights: return .insights
        case .tip: return .tip
        case .rest: return .rest
        case .offline: return .nap
        }
    }
}

extension TodayText {
    /// « Bonjour Camille », selon le moment.
    static func greeting(_ greeting: TodayGreeting, name: String?) -> String {
        let trimmed = name?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        switch (greeting, trimmed.isEmpty) {
        case (.morning, false): return String(localized: "today.greeting.morning.named \(trimmed)")
        case (.afternoon, false): return String(localized: "today.greeting.afternoon.named \(trimmed)")
        case (.evening, false): return String(localized: "today.greeting.evening.named \(trimmed)")
        case (.night, false): return String(localized: "today.greeting.night.named \(trimmed)")
        case (.morning, true): return String(localized: "today.greeting.morning")
        case (.afternoon, true): return String(localized: "today.greeting.afternoon")
        case (.evening, true): return String(localized: "today.greeting.evening")
        case (.night, true): return String(localized: "today.greeting.night")
        }
    }

    /// Une phrase courte sous la salutation, selon la pose.
    static func mood(_ pose: TodayMascotPose) -> String {
        switch pose {
        case .hello: return String(localized: "today.mood.hello")
        case .letsGo: return String(localized: "today.mood.letsGo")
        case .keepGoing: return String(localized: "today.mood.keepGoing")
        case .hydrate: return String(localized: "today.mood.hydrate")
        case .celebrate: return String(localized: "today.mood.celebrate")
        case .insights: return String(localized: "today.mood.insights")
        case .tip: return String(localized: "today.mood.tip")
        case .rest: return String(localized: "today.mood.rest")
        case .offline: return String(localized: "today.mood.offline")
        }
    }

    static func goalName(_ kind: DailyGoalKind) -> String {
        switch kind {
        case .eaten: return String(localized: "today.goals.eaten")
        case .active: return String(localized: "today.goals.active")
        case .water: return String(localized: "today.goals.water")
        case .steps: return String(localized: "today.goals.steps")
        case .balance: return String(localized: "today.goals.balance")
        }
    }

    static func goalSymbol(_ kind: DailyGoalKind) -> String {
        switch kind {
        case .eaten: return "fork.knife"
        case .active: return "flame.fill"
        case .water: return "drop.fill"
        case .steps: return "figure.walk"
        // La balance énergétique (apport − dépense), pas la balance de pesée : le poids garde `scalemass`.
        case .balance: return "plusminus.circle.fill"
        }
    }

    /// Une ligne d'objectif, cible comprise (« 1 110 / 2 100 kcal », « 1,2 l / 2,5 l », « — / 8 000 pas »).
    static func goalProgress(_ goal: DailyGoal) -> String {
        let value = goalValue(goal)
        guard let target = goal.goal else {
            return goal.value.map { goalWithUnit(goal.kind, $0) } ?? value
        }
        return "\(value) / \(goalWithUnit(goal.kind, target))"
    }

    /// La même chose pour VoiceOver : « 1 110 sur 2 100 kcal », « pas de donnée sur 8 000 pas ».
    static func goalAccessibilityValue(_ goal: DailyGoal) -> String {
        let value = goal.value.map { goalWithUnit(goal.kind, $0) } ?? String(localized: "today.goals.a11y.none")
        let text = goal.goal.map { String(localized: "today.goals.a11y.value \(value) \(goalWithUnit(goal.kind, $0))") } ?? value
        return goal.isMet ? text + ", " + String(localized: "today.goals.a11y.met") : text
    }

    /// Une valeur d'objectif avec son unité.
    static func goalWithUnit(_ kind: DailyGoalKind, _ value: Double) -> String {
        switch kind {
        case .water: return Format.liters(value)
        case .steps: return steps(value)
        case .balance: return String(localized: "today.unit.kcal \(signed(value))")
        case .eaten, .active: return kcal(value)
        }
    }

    /// L'âge d'une mesure ancienne (« hier », « il y a 3 j »), `nil` si elle est du jour.
    static func age(days: Int?) -> String? {
        guard let days, days > 0 else { return nil }
        return days == 1 ? String(localized: "today.age.yesterday") : String(localized: "today.age.days \(days)")
    }

    /// La même chose en toutes lettres pour VoiceOver.
    static func ageAccessibility(days: Int?) -> String? {
        guard let days, days > 0 else { return nil }
        return days == 1 ? String(localized: "today.age.yesterday") : String(localized: "today.age.days.a11y \(days)")
    }

    /// La valeur d'un objectif, courte (« 1 110 », « 1,2 L », « −410 »).
    static func goalValue(_ goal: DailyGoal) -> String {
        guard let value = goal.value else { return "—" }
        switch goal.kind {
        case .water: return Format.liters(value)
        case .balance: return signed(value)
        default: return Format.whole(value)
        }
    }

    /// Un nombre signé avec le vrai signe moins (« −410 », « +120 »).
    static func signed(_ value: Double) -> String {
        let rounded = value.rounded()
        if rounded < 0 { return "−" + Format.whole(-rounded) }
        if rounded > 0 { return "+" + Format.whole(rounded) }
        return "0"
    }

    // MARK: Semaine

    static func achievementSymbol(_ item: DayAchievement) -> String {
        switch item {
        case .workout: return "dumbbell.fill"
        case .steps: return "figure.walk"
        case .water: return "drop.fill"
        case .protein: return "fork.knife"
        }
    }

    static func achievementColor(_ item: DayAchievement) -> Color {
        switch item {
        case .workout: return .fadioCoral
        case .steps: return .fadioSuccess
        case .water: return .fadioSky
        case .protein: return .fadioViolet
        }
    }

    static func achievementName(_ item: DayAchievement) -> String {
        switch item {
        case .workout: return String(localized: "today.week.achievement.workout")
        case .steps: return String(localized: "today.week.achievement.steps")
        case .water: return String(localized: "today.week.achievement.water")
        case .protein: return String(localized: "today.week.achievement.protein")
        }
    }

    static func statName(_ kind: WeekStat.Kind) -> String {
        switch kind {
        case .kcal: return String(localized: "today.week.stats.kcal")
        case .steps: return String(localized: "today.week.stats.steps")
        case .water: return String(localized: "today.week.stats.water")
        case .workouts: return String(localized: "today.week.stats.workouts")
        }
    }

    static func statValue(_ kind: WeekStat.Kind, _ value: Double) -> String {
        switch kind {
        case .kcal: return kcal(value)
        case .steps, .workouts: return Format.whole(value)
        case .water: return Format.liters(value)
        }
    }

    /// « +320 kcal », « −0,2 l », « = » si rien ne bouge.
    static func statDelta(_ kind: WeekStat.Kind, _ delta: Double) -> String {
        let text = statValue(kind, abs(delta))
        if text == statValue(kind, 0) { return String(localized: "today.week.stats.same") }
        return (delta < 0 ? "−" : "+") + text
    }

    static func signedKg(_ value: Double) -> String {
        let text = Format.kg(abs(value))
        if value < -0.05 { return "−" + text }
        if value > 0.05 { return "+" + text }
        return text
    }

    static func streakName(_ key: String) -> String {
        switch key {
        case "logging": return String(localized: "today.streaks.logging")
        case "workouts", "workout": return String(localized: "today.streaks.workouts")
        case "hydration", "hydration_goal", "water": return String(localized: "today.streaks.hydration")
        case "steps", "steps_goal": return String(localized: "today.streaks.steps")
        case "protein": return String(localized: "today.streaks.protein")
        case "nutrition_goal": return String(localized: "today.streaks.nutrition")
        case "weight_log", "weight": return String(localized: "today.streaks.weight")
        // Une série que l'app ne connaît pas encore : un nom français, pas la clé du serveur.
        default: return String(localized: "you.streak.other")
        }
    }

    static func widgetName(_ widget: DashboardWidget) -> String {
        switch widget {
        case .energy: return String(localized: "today.widget.energy")
        case .now: return String(localized: "today.now.eyebrow")
        case .goals: return String(localized: "today.widget.goals")
        case .macros: return String(localized: "today.widget.macros")
        case .water: return String(localized: "home.water.title")
        case .steps: return String(localized: "today.feed.steps")
        case .weight: return String(localized: "today.feed.weight")
        case .workout: return String(localized: "today.widget.workout")
        case .sleep: return String(localized: "today.widget.sleep")
        case .streaks: return String(localized: "today.widget.streaks")
        case .journal: return String(localized: "today.feed.title")
        case .friends: return String(localized: "today.widget.friends")
        }
    }

    static func widgetSymbol(_ widget: DashboardWidget) -> String {
        switch widget {
        case .energy: return "flame.fill"
        case .now: return "sparkles"
        case .goals: return "target"
        case .macros: return "fork.knife"
        case .water: return "drop.fill"
        case .steps: return "figure.walk"
        case .weight: return "scalemass.fill"
        case .workout: return "dumbbell.fill"
        case .sleep: return "bed.double.fill"
        case .streaks: return "flame"
        case .journal: return "book.fill"
        case .friends: return "person.2.fill"
        }
    }

    static func sleepDuration(_ hours: Double) -> String {
        let minutes = Int((hours * 60).rounded())
        return Duration.seconds(minutes * 60).formatted(.units(allowed: [.hours, .minutes], width: .abbreviated))
    }

    static func percent(_ fraction: Double) -> String {
        let value = Int((fraction * 100).rounded())
        return value > 0 ? "+\(value) %" : value < 0 ? "−\(-value) %" : "0 %"
    }
}
