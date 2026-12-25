import SwiftUI
import Charts
import FadioFeatures

// Les cartes du haut du profil (refonte) : identité sportive, poids, série, corps, séances.

/// Avatar cerclé de la progression de niveau, nom, niveau et XP, puis trois chiffres (séances, série, records).
struct YouIdentityHeader: View {
    let person: PersonRow?
    let model: YouHomeModel
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(AppRouter.self) private var router
    @State private var showsPhoto = false

    var body: some View {
        VStack(spacing: FadioSpacing.m) {
            Button {
                showsPhoto = true
            } label: {
                ZStack {
                    if let progress = model.gamification.value?.levelProgress {
                        FadioRing(progress: progress, color: .fadioViolet, lineWidth: 5)
                            .frame(width: 104, height: 104)
                    }
                    YouAvatar(person: person, size: 84)
                }
                .frame(minWidth: 104, minHeight: 104)
                .overlay(alignment: .bottomTrailing) {
                    Image(systemName: "camera.fill")
                        .font(.footnote.weight(.bold))
                        .foregroundStyle(.white)
                        .frame(width: 32, height: 32)
                        .background(Color.fadioVioletFill, in: Circle())
                        .overlay(Circle().strokeBorder(Color.fadioBackground, lineWidth: 3))
                        .accessibilityHidden(true)
                }
                .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text("you.photo.title"))
            .accessibilityHint(Text("you.photo.hint"))
            .accessibilityIdentifier("you.photo")
            .sheet(isPresented: $showsPhoto) { ProfilePhotoSheet().fontDesign(.rounded) }
            VStack(spacing: FadioSpacing.xs) {
                YouPersonName(person: person)
                    .font(.title.weight(.heavy))
                    .foregroundStyle(Color.fadioInk)
                    .multilineTextAlignment(.center)
                if let username = person?.username, person?.name != nil {
                    Text(verbatim: "@\(username)")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Color.fadioInk2)
                }
                if let summary = model.gamification.value, summary.level != nil || summary.xp != nil {
                    levelPill(summary)
                }
            }
            .frame(maxWidth: .infinity)
            .accessibilityElement(children: .combine)

            stats
        }
    }

    @ViewBuilder
    private func levelPill(_ summary: GamificationSummary) -> some View {
        HStack(spacing: FadioSpacing.xxs) {
            Image(systemName: "star.fill")
                .imageScale(.small)
                .accessibilityHidden(true)
            if let level = summary.level {
                Text("you.level \(level)")
            }
            if summary.level != nil, summary.xp != nil {
                Text(verbatim: "·").accessibilityHidden(true)
            }
            if let xp = summary.xp {
                if let next = summary.nextLevelXp {
                    Text("you.home.xpOf \(Format.whole(xp)) \(Format.whole(next))")
                        .monospacedDigit()
                } else {
                    Text("you.xp \(Format.whole(xp))")
                        .monospacedDigit()
                }
            }
        }
        .font(.subheadline.weight(.bold))
        .foregroundStyle(Color.fadioVioletText)
        .padding(.horizontal, FadioSpacing.s)
        .padding(.vertical, FadioSpacing.xxs + 2)
        .background(Color.fadioViolet.opacity(0.12), in: Capsule())
        .accessibilityElement(children: .combine)
        .accessibilityValue(summary.levelProgress.map { Text($0, format: .percent.precision(.fractionLength(0))) } ?? Text(verbatim: ""))
    }

    private var stats: some View {
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: FadioSpacing.xs)) : AnyLayout(HStackLayout(spacing: FadioSpacing.xs))
        return layout {
            Button {
                router.present(.workout(.history))
            } label: {
                stat(value: model.totalWorkoutCount.map { Text($0, format: .number) }, label: "you.home.stat.workouts", color: .fadioInk)
            }
            stat(value: model.mainStreak.map { Text("you.days \($0.current ?? 0)") }, label: "you.home.stat.streak", color: .fadioAmberText,
                 symbol: "flame.fill")
            Button {
                router.present(.workout(.history))
            } label: {
                stat(value: recordsText, label: "you.home.stat.records", color: .fadioCoralText)
            }
        }
        .buttonStyle(.plain)
    }

    private var recordsText: Text? {
        guard let count = model.records.value else { return nil }
        if count >= YouHomeModel.recordLimit { return Text("you.home.records.many \(YouHomeModel.recordLimit)") }
        return Text(count, format: .number)
    }

    private func stat(value: Text?, label: LocalizedStringKey, color: Color, symbol: String? = nil) -> some View {
        VStack(spacing: 2) {
            HStack(spacing: 2) {
                if let symbol {
                    Image(systemName: symbol)
                        .foregroundStyle(Color.fadioAmber)
                        .accessibilityHidden(true)
                }
                (value ?? Text(verbatim: "–"))
                    .font(.title2.weight(.heavy))
                    .monospacedDigit()
                    .foregroundStyle(color)
            }
            Text(label)
                .font(.caption.weight(.semibold))
                .foregroundStyle(Color.fadioInk2)
        }
        .frame(maxWidth: .infinity, minHeight: 64)
        .padding(.vertical, FadioSpacing.xs)
        .background(Color.fadioSurface, in: RoundedRectangle(cornerRadius: FadioRadius.card, style: .continuous))
        .fadioShadow()
        .accessibilityElement(children: .combine)
    }
}

// MARK: Poids

/// Le poids sur 30 jours : dernière pesée, moyenne lissée sur 7 jours, écart, courbe.
struct YouWeightCard: View {
    let model: YouHomeModel
    let context: FadioContext

    var body: some View {
        NavigationLink(value: YouSheet.weightHistory) {
            YouCard(title: "you.weight.card", symbol: "scalemass") {
                switch model.weight {
                case .failed(let error, .none):
                    Text(verbatim: error.userMessage)
                        .font(.subheadline)
                        .foregroundStyle(Color.fadioInk2)
                case .idle, .loading(.none):
                    Text(verbatim: Format.kg(70))
                        .font(.title.weight(.heavy))
                        .fadioSkeleton(true)
                default:
                    content
                }
            }
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private var content: some View {
        if let trend = model.weightTrend {
            HStack(alignment: .firstTextBaseline, spacing: FadioSpacing.xs) {
                Text(verbatim: Format.kg(trend.latest.kg))
                    .font(.largeTitle.weight(.heavy))
                    .monospacedDigit()
                    .foregroundStyle(Color.fadioInk)
                if let change = trend.change30 {
                    Text("you.weight.change30 \(YouWeightFormat.signed(change))")
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(Color.fadioInk2)
                }
            }
            .accessibilityElement(children: .combine)
            // Une pesée ancienne dit son âge : « 72 kg » seul laisserait croire qu'elle est d'aujourd'hui.
            let age = MeasuredValues.ageDays(of: trend.latest.day, today: context.today)
            if let ageText = TodayText.age(days: age) {
                Text("you.weight.latest.age \(ageText)")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Color.fadioInk2)
                    .accessibilityLabel(Text("you.weight.latest.age \(TodayText.ageAccessibility(days: age) ?? ageText)"))
            }
            if let average = trend.average7 {
                Text("you.weight.average7 \(Format.kg(average))")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Color.fadioVioletText)
            }
            if model.recentWeight.count > 1 {
                YouWeightChart(points: model.recentWeight, context: context)
                    .frame(height: 120)
                    .chartXAxis(.hidden)
            }
            Text("you.weight.trend.footer")
                .font(.caption)
                .foregroundStyle(Color.fadioInk2)
        } else {
            FadioEmptyLine("you.weight.empty.message", pose: .insights)
        }
    }
}

enum YouWeightFormat {
    static func signed(_ value: Double) -> String {
        (value > 0 ? "+" : "") + Format.kg(value)
    }
}

// MARK: Série

/// Les deux dernières semaines : séance, journée notée, repos prévu (qui protège la série).
struct YouStreakCard: View {
    let model: YouHomeModel
    let context: FadioContext
    @ScaledMetric private var cell: CGFloat = 32

    var body: some View {
        VStack(alignment: .leading, spacing: FadioSpacing.s) {
            FadioSectionHeader("you.streak.title") {
                if let streak = model.mainStreak, let current = streak.current {
                    Text("you.streak.current \(current)")
                        .foregroundStyle(Color.fadioAmberText)
                }
            }
            FadioCard {
                let days = model.streakDays
                VStack(spacing: FadioSpacing.xs) {
                    ForEach(0..<2, id: \.self) { week in
                        HStack(spacing: 0) {
                            ForEach(days.dropFirst(week * 7).prefix(7)) { day in
                                dayCell(day)
                                    .frame(maxWidth: .infinity)
                            }
                        }
                    }
                }
                if let joker = model.streakJoker { jokerLine(joker) }
                Text("you.streak.footer")
                    .font(.caption)
                    .foregroundStyle(Color.fadioInk2)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func jokerLine(_ joker: StreakJoker) -> some View {
        let isAtStake = joker == .atStake
        let symbol: String = { if case .atStake = joker { return "exclamationmark.shield.fill" } else { return "shield.fill" } }()
        return HStack(alignment: .firstTextBaseline, spacing: FadioSpacing.xs) {
            Image(systemName: symbol)
                .foregroundStyle(isAtStake ? Color.fadioAmberText : Color.fadioVioletText)
                .accessibilityHidden(true)
            jokerText(joker)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Color.fadioInk)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("you.streak.joker")
    }

    private func jokerText(_ joker: StreakJoker) -> Text {
        switch joker {
        case .ready: return Text("you.streak.joker.ready")
        case .atStake: return Text("you.streak.joker.atStake")
        case .used(let back):
            var style = Date.FormatStyle.dateTime.day().month(.wide)
            style.timeZone = context.timeZone()
            return Text("you.streak.joker.used \(context.startOfDay(back).formatted(style))")
        case .lost: return Text("you.streak.joker.lost")
        }
    }

    private func dayCell(_ day: StreakDay) -> some View {
        let date = context.startOfDay(day.day)
        return VStack(spacing: 2) {
            ZStack {
                Circle()
                    .fill(fill(day))
                if let symbol = symbol(for: day.state) {
                    Image(systemName: symbol)
                        .font(.system(size: cell * 0.4, weight: .bold))
                        .foregroundStyle(day.isToday ? Color.white : color(day.state))
                }
            }
            .frame(width: cell, height: cell)
            context.dayText(date, weekdayStyle)
                .font(.caption2.weight(day.isToday ? .heavy : .semibold))
                .foregroundStyle(day.isToday ? Color.fadioInk : Color.fadioInk2)
        }
        .frame(minHeight: 44)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(context.dayText(date, accessibleStyle))
        .accessibilityValue(Text(stateKey(day.state)))
        .accessibilityAddTraits(day.isToday ? .isSelected : [])
    }

    private var weekdayStyle: Date.FormatStyle {
        var style = Date.FormatStyle.dateTime.weekday(.narrow)
        style.timeZone = context.timeZone()
        return style
    }

    private var accessibleStyle: Date.FormatStyle {
        var style = Date.FormatStyle.dateTime.weekday(.wide).day().month(.wide)
        style.timeZone = context.timeZone()
        return style
    }

    private func fill(_ day: StreakDay) -> Color {
        if day.state == .future || day.state == .empty { return .fadioSurface2 }
        return day.isToday ? color(day.state) : color(day.state).opacity(0.18)
    }

    private func color(_ state: StreakDayState) -> Color {
        switch state {
        case .workout: return .fadioCoral
        case .logged: return .fadioSuccess
        case .rest: return .fadioViolet
        case .joker: return .fadioAmber
        case .empty, .future: return .fadioInk3
        }
    }

    private func symbol(for state: StreakDayState) -> String? {
        switch state {
        case .workout: return "flame.fill"
        case .logged: return "checkmark"
        case .rest: return "moon.fill"
        case .joker: return "shield.fill"
        case .empty, .future: return nil
        }
    }

    private func stateKey(_ state: StreakDayState) -> LocalizedStringKey {
        switch state {
        case .workout: return "you.streak.state.workout"
        case .logged: return "you.streak.state.logged"
        case .rest: return "you.streak.state.rest"
        case .joker: return "you.streak.state.joker"
        case .empty: return "you.streak.state.empty"
        case .future: return "you.streak.state.future"
        }
    }
}

// MARK: Corps

/// Les mensurations de la période (dernière valeur et écart) et l'accès à la saisie.
struct YouBodyCard: View {
    let model: YouHomeModel
    let context: FadioContext
    @Environment(AppRouter.self) private var router
    @ScaledMetric private var cellWidth: CGFloat = 96

    var body: some View {
        VStack(alignment: .leading, spacing: FadioSpacing.s) {
            FadioSectionHeader("you.body.title") {
                Button {
                    router.present(.today(.weight(day: context.today)))
                } label: {
                    Text("you.body.measure")
                        .foregroundStyle(Color.fadioVioletText)
                        .frame(minHeight: 44)
                }
            }
            FadioCard {
                let changes = model.measurements
                if changes.isEmpty {
                    FadioEmptyLine("you.body.empty", pose: .tip)
                } else {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: cellWidth), spacing: FadioSpacing.s)], alignment: .leading,
                              spacing: FadioSpacing.s) {
                        ForEach(changes) { change in
                            measurement(change)
                        }
                    }
                }
                Text("you.body.footer")
                    .font(.caption)
                    .foregroundStyle(Color.fadioInk2)
            }
        }
    }

    private func measurement(_ change: MeasurementChange) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(YouMeasurementText.name(change.kind))
                .font(.caption.weight(.semibold))
                .foregroundStyle(Color.fadioInk2)
            Text(verbatim: YouMeasurementText.value(change.latest, kind: change.kind))
                .font(.title3.weight(.heavy))
                .monospacedDigit()
                .foregroundStyle(Color.fadioInk)
            if let delta = change.delta {
                Text(verbatim: YouMeasurementText.signed(delta, kind: change.kind))
                    .font(.caption.weight(.bold))
                    .monospacedDigit()
                    .foregroundStyle(Color.fadioInk2)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(FadioSpacing.xs)
        .background(Color.fadioSurface2, in: RoundedRectangle(cornerRadius: FadioRadius.control, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}

enum YouMeasurementText {
    static func name(_ kind: MeasurementKind) -> LocalizedStringKey {
        switch kind {
        case .waist: return "you.body.waist"
        case .hips: return "you.body.hips"
        case .chest: return "you.body.chest"
        case .arm: return "you.body.arm"
        case .thigh: return "you.body.thigh"
        case .neck: return "you.body.neck"
        case .bodyFat: return "you.body.bodyFat"
        }
    }

    static func value(_ value: Double, kind: MeasurementKind) -> String {
        if kind == .bodyFat {
            return (value / 100).formatted(.percent.precision(.fractionLength(0...1)))
        }
        return Format.cm(value)
    }

    static func signed(_ value: Double, kind: MeasurementKind) -> String {
        (value > 0 ? "+" : "") + Self.value(value, kind: kind)
    }
}

// MARK: Séances

/// Séances terminées par semaine (12 semaines), vers l'historique.
struct YouWorkoutsCard: View {
    let model: YouHomeModel
    let context: FadioContext
    @Environment(AppRouter.self) private var router

    var body: some View {
        Button {
            router.present(.workout(.history))
        } label: {
            YouCard(title: "you.workouts.title", symbol: "dumbbell") {
                switch model.weeklyWorkouts {
                case .failed(let error, .none):
                    Text(verbatim: error.userMessage)
                        .font(.subheadline)
                        .foregroundStyle(Color.fadioInk2)
                default:
                    if let weeks = model.weeklyWorkouts.value {
                        Text("you.workouts.thisWeek \(weeks.last?.count ?? 0)")
                            .font(.headline)
                            .foregroundStyle(Color.fadioInk)
                        YouWeeklyWorkoutsChart(weeks: weeks, context: context)
                            .frame(height: 110)
                            .chartXAxis(.hidden)
                    } else {
                        Text("you.workouts.thisWeek \(3)")
                            .font(.headline)
                            .fadioSkeleton(true)
                    }
                }
            }
        }
        .buttonStyle(.plain)
    }
}
