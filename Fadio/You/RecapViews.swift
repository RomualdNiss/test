import SwiftUI
import FadioFeatures

// « Mes stats » : le récap d'une semaine, d'un mois ou d'une année, à partager en image (RecapShareViews.swift).

struct YouRecapView: View {
    @Environment(\.fadioContext) private var context

    var body: some View {
        RecapContent(model: RecapModel(context: context))
    }
}

private struct RecapContent: View {
    @State private var model: RecapModel
    @State private var sharing = false
    @Environment(AppModel.self) private var app

    init(model: RecapModel) {
        _model = State(wrappedValue: model)
    }

    /// On recharge quand la période change, et après chaque vidage de la file.
    private struct LoadKey: Equatable {
        var period: RecapPeriod
        var generation: Int
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: FadioSpacing.l) {
                kindPicker
                periodBar
                stateContent
            }
            .padding(FadioSpacing.m)
        }
        .refreshable { await model.load() }
        .background(Color.fadioBackground.ignoresSafeArea())
        .navigationTitle("recap.title")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button {
                    sharing = true
                } label: {
                    Label("recap.share.action", systemImage: "square.and.arrow.up")
                }
                .disabled(shareable == nil)
                .accessibilityIdentifier("recap.share")
            }
        }
        .sheet(isPresented: $sharing) {
            if let stats = shareable {
                RecapShareSheet(stats: stats)
            }
        }
        .task(id: LoadKey(period: model.period, generation: app.syncGeneration)) { await model.load() }
    }

    private var shareable: RecapStats? {
        guard let stats = model.state.value, stats.hasData else { return nil }
        return stats
    }

    // MARK: Période

    private var kindPicker: some View {
        Picker("recap.kind", selection: Binding(get: { model.period.kind }, set: { model.select($0) })) {
            Text("recap.kind.week").tag(ShareRecapPeriod.week)
            Text("recap.kind.month").tag(ShareRecapPeriod.month)
            Text("recap.kind.year").tag(ShareRecapPeriod.year)
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .accessibilityIdentifier("recap.kind")
    }

    private var periodBar: some View {
        VStack(spacing: FadioSpacing.xxs) {
            HStack(spacing: FadioSpacing.xs) {
                Button {
                    Haptics.selection()
                    model.goPrevious()
                } label: {
                    Image(systemName: "chevron.left")
                }
                .buttonStyle(.fadioIcon)
                .accessibilityLabel(Text("recap.previous"))
                VStack(spacing: 2) {
                    Text(verbatim: RecapText.title(model.period))
                        .font(.headline.weight(.heavy))
                        .foregroundStyle(Color.fadioInk)
                    statusText
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Color.fadioInk2)
                }
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)
                .accessibilityElement(children: .combine)
                .accessibilityAddTraits(.isHeader)
                Button {
                    Haptics.selection()
                    model.goNext()
                } label: {
                    Image(systemName: "chevron.right")
                }
                .buttonStyle(.fadioIcon)
                .disabled(!model.canGoNext)
                .opacity(model.canGoNext ? 1 : 0.35)
                .accessibilityLabel(Text("recap.next"))
            }
            if !model.isCurrent {
                Button {
                    model.goCurrent()
                } label: {
                    Text("recap.backToCurrent")
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(Color.fadioVioletText)
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
    }

    private var statusText: Text {
        model.isCurrent ? Text("recap.status.current \(model.elapsedDays)") : Text("recap.status.finished")
    }

    // MARK: États

    @ViewBuilder
    private var stateContent: some View {
        if let stats = model.state.value {
            if model.state.isStale { YouStaleNote() }
            missingNote
            if stats.hasData {
                RecapSummary(stats: stats, today: model.today) { sharing = true }
            } else if model.state.isLoading {
                loading
            } else {
                YouEmptyView(title: "recap.empty.title", message: "recap.empty.message", symbol: "calendar")
                    .frame(minHeight: 280)
            }
        } else if let error = model.state.error {
            ErrorStateView(message: error.userMessage) { await model.load() }
                .frame(minHeight: 280)
        } else {
            loading
        }
    }

    private var loading: some View {
        LoadingStateView()
            .frame(minHeight: 280)
    }

    @ViewBuilder
    private var missingNote: some View {
        switch model.missing {
        case .sessions: note("recap.missing.sessions")
        case .journal: note("recap.missing.journal")
        case nil: EmptyView()
        }
    }

    private func note(_ text: LocalizedStringKey) -> some View {
        Label(text, systemImage: "exclamationmark.triangle")
            .font(.footnote.weight(.semibold))
            .foregroundStyle(Color.fadioInk2)
            .accessibilityElement(children: .combine)
    }
}

// MARK: Le contenu

private struct RecapSummary: View {
    let stats: RecapStats
    let today: DayKey
    let share: () -> Void
    @Environment(\.dynamicTypeSize) private var typeSize

    private static let training: [RecapStatID] = [.sessions, .activeDays, .duration, .calories, .volume, .distance, .sets, .reps]
    private static let daily: [RecapStatID] = [.kcalInAverage, .weightDelta, .stepsAverage, .steps]
    private static let highlights: [RecapStatID] = [.streak, .records, .sessionsPerWeek, .averageSession, .bestDay, .bestMonth, .favourite]

    var body: some View {
        FadioCard {
            RecapCalendar(stats: stats, today: today)
        }
        Button(action: share) {
            Label("recap.share.action", systemImage: "square.and.arrow.up")
        }
        .buttonStyle(.fadioPrimary)
        tiles("recap.section.training", Self.training)
        highlightList
        tiles("recap.section.daily", Self.daily)
        Text("recap.footer")
            .font(.caption)
            .foregroundStyle(Color.fadioInk2)
    }

    private var columns: [GridItem] {
        [GridItem(.adaptive(minimum: typeSize.isAccessibilitySize ? 240 : 140), spacing: FadioSpacing.s, alignment: .top)]
    }

    private func tiles(_ title: LocalizedStringKey, _ ids: [RecapStatID]) -> some View {
        VStack(alignment: .leading, spacing: FadioSpacing.s) {
            FadioSectionHeader(title)
            LazyVGrid(columns: columns, alignment: .leading, spacing: FadioSpacing.s) {
                ForEach(ids, id: \.self) { id in
                    tile(id)
                }
            }
        }
    }

    private func tile(_ id: RecapStatID) -> some View {
        let value = RecapCatalog.value(of: id, in: stats).map { RecapText.value($0) }
        return FadioCard(padding: FadioSpacing.s, spacing: FadioSpacing.xs) {
            HStack(spacing: FadioSpacing.xs) {
                FadioIconBadge(systemName: RecapText.tileSymbol(id), color: RecapText.tileColor(id))
                Text(RecapText.label(id))
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Color.fadioInk2)
                    .lineLimit(typeSize.isAccessibilitySize ? nil : 1)
                    .minimumScaleFactor(0.8)
            }
            // Un tiret : la donnée n'a pas été notée, ce n'est pas zéro.
            Text(verbatim: value ?? "—")
                .font(.title3.weight(.heavy))
                .monospacedDigit()
                .foregroundStyle(value == nil ? Color.fadioInk3 : Color.fadioInk)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(RecapText.label(id)))
        .accessibilityValue(value.map { Text(verbatim: $0) } ?? Text("recap.value.unknown"))
    }

    @ViewBuilder
    private var highlightList: some View {
        let list = Self.highlights.compactMap { id in
            RecapCatalog.value(of: id, in: stats).map { RecapStat(id: id, value: $0) }
        }
        if !list.isEmpty {
            VStack(alignment: .leading, spacing: FadioSpacing.s) {
                FadioSectionHeader("recap.section.highlights")
                FadioCard(spacing: 0) {
                    ForEach(list) { stat in
                        if stat.id != list.first?.id {
                            Divider().overlay(Color.fadioLine)
                        }
                        highlightRow(stat)
                    }
                }
            }
        }
    }

    private func highlightRow(_ stat: RecapStat) -> some View {
        let label = Text(RecapText.label(stat.id))
            .font(.subheadline)
            .foregroundStyle(Color.fadioInk2)
        let value = Text(verbatim: RecapText.value(stat.value))
            .font(.subheadline.weight(.heavy))
            .monospacedDigit()
            .foregroundStyle(Color.fadioInk)
        return ViewThatFits(in: .horizontal) {
            HStack(spacing: FadioSpacing.xs) {
                label
                Spacer(minLength: FadioSpacing.xs)
                value
            }
            VStack(alignment: .leading, spacing: 2) {
                label
                value
            }
        }
        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

// MARK: Le calendrier

/// La grille des jours : une semaine ou un mois du lundi au dimanche, ou douze lignes pour une année.
/// Plus la case est violette, plus la journée a compté de séances.
private struct RecapCalendar: View {
    let stats: RecapStats
    let today: DayKey

    var body: some View {
        if stats.period.kind == .year {
            yearGrid
        } else {
            dayGrid
        }
        legend
    }

    private var dayGrid: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 7), spacing: 6) {
            ForEach(Array(RecapText.weekdayLetters.enumerated()), id: \.offset) { item in
                Text(verbatim: item.element)
                    .font(.caption.weight(.heavy))
                    .foregroundStyle(Color.fadioInk2)
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                    .accessibilityHidden(true)
            }
            ForEach(Array(stats.weeks.joined().enumerated()), id: \.offset) { item in
                if let day = item.element {
                    dayCell(day)
                } else {
                    Color.clear
                        .aspectRatio(1, contentMode: .fit)
                        .accessibilityHidden(true)
                }
            }
        }
    }

    private func dayCell(_ day: RecapDay) -> some View {
        let isFuture = day.day > today
        let shape = RoundedRectangle(cornerRadius: 10, style: .continuous)
        return shape
            .fill(isFuture ? Color.clear : RecapText.fill(day.intensity))
            .aspectRatio(1, contentMode: .fit)
            .overlay {
                Text(verbatim: String(day.day.day))
                    .font(.footnote.weight(.bold))
                    .monospacedDigit()
                    .foregroundStyle(numberColor(day, isFuture: isFuture))
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                    .padding(2)
            }
            .overlay(alignment: .bottom) {
                // Deux séances ou plus : un point, pour ne pas compter sur la seule teinte.
                if day.intensity == .several {
                    Circle().fill(Color.white).frame(width: 5, height: 5).padding(.bottom, 4)
                }
            }
            .overlay {
                if day.day == today {
                    shape.strokeBorder(Color.fadioVioletText, lineWidth: 2)
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text(verbatim: RecapText.dayName(day.day)))
            .accessibilityValue(isFuture ? Text("recap.day.future") : dayValue(day))
    }

    private func numberColor(_ day: RecapDay, isFuture: Bool) -> Color {
        if isFuture { return .fadioInk3 }
        switch day.intensity {
        case .none: return .fadioInk2
        case .logged, .one: return .fadioInk
        case .several: return .white
        }
    }

    private func dayValue(_ day: RecapDay) -> Text {
        if day.sessionCount > 0 { return Text("recap.day.sessions \(day.sessionCount)") }
        if day.isRest { return Text("recap.day.rest") }
        return day.hasEntry ? Text("recap.day.logged") : Text("recap.day.empty")
    }

    private var yearGrid: some View {
        VStack(spacing: 3) {
            ForEach(stats.months) { row in
                HStack(spacing: 2) {
                    Text(verbatim: RecapText.shortMonth(row.month))
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(Color.fadioInk2)
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                        .frame(width: 36, alignment: .leading)
                    ForEach(Array(row.cells.enumerated()), id: \.offset) { item in
                        yearCell(item.element)
                    }
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(Text(verbatim: RecapText.title(RecapPeriod(.month, containing: DayMath.firstDay(of: row.month)))))
                .accessibilityValue(Text("recap.day.sessions \(row.totals.sessions)"))
            }
        }
        // Les initiales des mois restent petites : 31 cases doivent tenir à côté. VoiceOver lit le mois entier.
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
    }

    private func yearCell(_ day: RecapDay?) -> some View {
        let color: Color
        if let day {
            color = day.day > today ? Color.fadioTrack.opacity(0.4) : RecapText.fill(day.intensity)
        } else {
            color = .clear
        }
        return RoundedRectangle(cornerRadius: 2, style: .continuous)
            .fill(color)
            .frame(maxWidth: .infinity)
            .frame(height: 15)
    }

    private var legend: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: FadioSpacing.m) { legendItems }
            VStack(alignment: .leading, spacing: FadioSpacing.xxs) { legendItems }
        }
    }

    @ViewBuilder
    private var legendItems: some View {
        legendItem(.one, "recap.legend.one")
        legendItem(.several, "recap.legend.several")
        legendItem(.logged, "recap.legend.logged")
    }

    private func legendItem(_ intensity: RecapIntensity, _ text: LocalizedStringKey) -> some View {
        HStack(spacing: FadioSpacing.xxs) {
            RoundedRectangle(cornerRadius: 4, style: .continuous)
                .fill(RecapText.fill(intensity))
                .frame(width: 14, height: 14)
                .accessibilityHidden(true)
            Text(text)
        }
        .font(.caption.weight(.semibold))
        .foregroundStyle(Color.fadioInk2)
    }
}

// MARK: Mots, formats, couleurs

/// Traduit les chiffres du récap : la même lecture à l'écran et sur l'image.
enum RecapText {
    static func label(_ id: RecapStatID) -> LocalizedStringResource {
        switch id {
        case .sessions: return "recap.stat.sessions"
        case .sessionsPerWeek: return "recap.stat.sessionsPerWeek"
        case .activeDays: return "recap.stat.activeDays"
        case .activeRate: return "recap.stat.activeRate"
        case .streak: return "recap.stat.streak"
        case .restDays: return "recap.stat.restDays"
        case .records: return "recap.stat.records"
        case .duration: return "recap.stat.duration"
        case .averageSession: return "recap.stat.averageSession"
        case .volume: return "recap.stat.volume"
        case .sets: return "recap.stat.sets"
        case .reps: return "recap.stat.reps"
        case .distance: return "recap.stat.distance"
        case .calories: return "recap.stat.calories"
        case .heartRateAverage: return "recap.stat.heartRateAverage"
        case .heartRateMax: return "recap.stat.heartRateMax"
        case .favourite: return "recap.stat.favourite"
        case .bestDay: return "recap.stat.bestDay"
        case .bestMonth: return "recap.stat.bestMonth"
        case .kcalInAverage: return "recap.stat.kcalInAverage"
        case .kcalOutAverage: return "recap.stat.kcalOutAverage"
        case .balanceAverage: return "recap.stat.balanceAverage"
        case .kcalInTotal: return "recap.stat.kcalInTotal"
        case .kcalOutTotal: return "recap.stat.kcalOutTotal"
        case .balanceTotal: return "recap.stat.balanceTotal"
        case .proteinAverage: return "recap.stat.proteinAverage"
        case .carbsAverage: return "recap.stat.carbsAverage"
        case .fatAverage: return "recap.stat.fatAverage"
        case .macroSplit: return "recap.stat.macroSplit"
        case .waterAverage: return "recap.stat.waterAverage"
        case .loggedDays: return "recap.stat.loggedDays"
        case .stepsAverage: return "recap.stat.stepsAverage"
        case .steps: return "recap.stat.steps"
        case .weightDelta: return "recap.stat.weightDelta"
        case .weightStart: return "recap.stat.weightStart"
        case .weightEnd: return "recap.stat.weightEnd"
        case .bodyFatEnd: return "recap.stat.bodyFatEnd"
        case .bodyFatDelta: return "recap.stat.bodyFatDelta"
        case .waistEnd: return "recap.stat.waistEnd"
        case .waistDelta: return "recap.stat.waistDelta"
        case .sleepAverage: return "recap.stat.sleepAverage"
        case .sleepQualityAverage: return "recap.stat.sleepQualityAverage"
        case .restingHeartRateAverage: return "recap.stat.restingHeartRateAverage"
        case .hrvAverage: return "recap.stat.hrvAverage"
        case .sorenessAverage: return "recap.stat.sorenessAverage"
        case .moodAverage: return "recap.stat.moodAverage"
        }
    }

    static func group(_ group: RecapStatGroup) -> LocalizedStringKey {
        switch group {
        case .training: return "recap.section.training"
        case .nutrition: return "recap.section.nutrition"
        case .body: return "recap.section.body"
        case .recovery: return "recap.section.recovery"
        }
    }

    static func value(_ value: RecapValue) -> String {
        switch value {
        case .count(let number): return Format.whole(number)
        case .decimal(let number): return tenth(number)
        case .ratio(let part, let total): return "\(part) / \(total)"
        case .percent(let number): return percent(number)
        case .days(let count): return String(localized: "you.days \(count)")
        case .minutes(let minutes):
            return Duration.seconds((minutes * 60).rounded()).formatted(.units(allowed: [.hours, .minutes], width: .abbreviated))
        case .volume(let kilograms): return Format.kg(kilograms.rounded())
        case .weight(let kilograms): return Format.kg(kilograms)
        case .weightChange(let kilograms): return sign(kilograms) + Format.kg(abs(kilograms))
        case .kilometers(let distance): return kilometers(distance)
        case .kcal(let kcal): return String(localized: "recap.value.kcal \(Format.whole(kcal))")
        case .kcalChange(let kcal): return String(localized: "recap.value.kcal \(sign(kcal) + Format.whole(abs(kcal)))")
        case .beatsPerMinute(let rate): return String(localized: "recap.value.bpm \(Format.whole(rate))")
        case .milliseconds(let time): return String(localized: "recap.value.ms \(Format.whole(time))")
        case .grams(let grams): return Format.grams(grams)
        case .liters(let liters): return Format.liters(liters)
        case .centimeters(let length): return Format.cm(length)
        case .centimetersChange(let length): return sign(length) + Format.cm(abs(length))
        case .percentChange(let points): return String(localized: "recap.value.points \(sign(points) + tenth(abs(points)))")
        case .outOfFive(let note): return String(localized: "recap.value.outOfFive \(tenth(note))")
        case .named(let name, let times): return "\(name) ×\(times)"
        case .day(let day): return date(day).formatted(.dateTime.day().month(.abbreviated))
        case .month(let month): return capitalized(date(DayMath.firstDay(of: month)).formatted(.dateTime.month(.wide)))
        case .split(let protein, let carbs, let fat): return "\(protein) / \(carbs) / \(fat)"
        }
    }

    // MARK: Dates

    /// « 26 oct. – 1 nov. 2026 », « Octobre 2026 » ou « 2026 ».
    static func title(_ period: RecapPeriod) -> String {
        switch period.kind {
        case .week:
            let start = date(period.start).formatted(.dateTime.day().month(.abbreviated))
            let end = date(period.end).formatted(.dateTime.day().month(.abbreviated).year())
            return start + " – " + end
        case .month: return capitalized(date(period.start).formatted(.dateTime.month(.wide).year()))
        case .year: return period.key
        }
    }

    static func dayName(_ day: DayKey) -> String {
        date(day).formatted(.dateTime.weekday(.wide).day().month(.wide))
    }

    static func shortMonth(_ month: MonthKey) -> String {
        capitalized(date(DayMath.firstDay(of: month)).formatted(.dateTime.month(.abbreviated)))
    }

    /// « L M M J V S D », dans la langue de l'app, lundi en premier.
    static var weekdayLetters: [String] {
        // Le 1er janvier 2024 était un lundi.
        (1...7).compactMap { DayKey(String(format: "2024-01-%02d", $0)) }
            .map { date($0).formatted(.dateTime.weekday(.narrow)).uppercased() }
    }

    /// Midi : le jour reste le même quel que soit le fuseau de l'affichage (celui de l'iPhone).
    private static func date(_ day: DayKey) -> Date {
        Calendar(identifier: .gregorian).date(from: DateComponents(year: day.year, month: day.month, day: day.day, hour: 12)) ?? .now
    }

    // MARK: Nombres

    private static func tenth(_ value: Double) -> String {
        value.formatted(.number.precision(.fractionLength(0...1)))
    }

    private static func percent(_ value: Double) -> String {
        (value / 100).formatted(.percent.precision(.fractionLength(0...1)))
    }

    private static func kilometers(_ value: Double) -> String {
        Measurement(value: value, unit: UnitLength.kilometers)
            .formatted(.measurement(width: .abbreviated, usage: .asProvided, numberFormatStyle: .number.precision(.fractionLength(0...1))))
    }

    private static func sign(_ value: Double) -> String {
        value > 0 ? "+" : (value < 0 ? "−" : "")
    }

    private static func capitalized(_ text: String) -> String {
        text.prefix(1).uppercased() + text.dropFirst()
    }

    // MARK: Couleurs et symboles

    /// Violet = activité. Les paliers clairs gardent un chiffre lisible par-dessus.
    static func fill(_ intensity: RecapIntensity) -> Color {
        switch intensity {
        case .none: return Color.fadioTrack.opacity(0.7)
        case .logged: return Color.fadioViolet.opacity(0.16)
        case .one: return Color.fadioViolet.opacity(0.45)
        case .several: return Color.fadioVioletFill
        }
    }

    static func tileSymbol(_ id: RecapStatID) -> String {
        switch id {
        case .sessions: return "dumbbell.fill"
        case .activeDays: return "calendar"
        case .duration: return "clock.fill"
        case .calories: return "flame.fill"
        case .volume: return "scalemass.fill"
        case .distance: return "point.topleft.down.to.point.bottomright.curvepath"
        case .sets: return "list.number"
        case .reps: return "repeat"
        case .kcalInAverage: return "fork.knife"
        case .weightDelta: return "chart.line.uptrend.xyaxis"
        case .stepsAverage, .steps: return "figure.walk"
        default: return "chart.bar.fill"
        }
    }

    static func tileColor(_ id: RecapStatID) -> Color {
        switch id {
        case .kcalInAverage, .weightDelta: return .fadioViolet
        case .stepsAverage, .steps, .distance: return .fadioSky
        default: return .fadioCoral
        }
    }
}
