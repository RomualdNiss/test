import SwiftUI
import WidgetKit
import FadioFeatures

// Widgets Poids et Semaine sport : ce qui avance sur plusieurs jours.

/// Une entrée portant un instantané déposé par l'app ; nil : pas connecté, ou app pas encore ouverte.
struct FileEntry<Value: Codable & Equatable & Sendable>: TimelineEntry {
    let date: Date
    let value: Value?
}

/// Lit un fichier du groupe d'apps ; redessine à minuit, pour les widgets qui dépendent du jour.
struct FileProvider<Value: Codable & Equatable & Sendable>: TimelineProvider {
    let sample: @Sendable () -> Value
    let file: @Sendable (URL) -> SurfaceFile<Value>

    func placeholder(in context: Context) -> FileEntry<Value> { FileEntry(date: .now, value: sample()) }

    func getSnapshot(in context: Context, completion: @escaping (FileEntry<Value>) -> Void) {
        completion(context.isPreview ? placeholder(in: context) : FileEntry(date: .now, value: load()))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<FileEntry<Value>>) -> Void) {
        let now = Date()
        let value = load()
        let midnight = Calendar.current.date(byAdding: .day, value: 1, to: Calendar.current.startOfDay(for: now)) ?? now.addingTimeInterval(86_400)
        completion(Timeline(entries: [FileEntry(date: now, value: value), FileEntry(date: midnight, value: value)], policy: .atEnd))
    }

    private func load() -> Value? { FadioShared.containerURL.flatMap { file($0).load() } }
}

// MARK: Poids

/// Widget Poids (petit, moyen, écran verrouillé) : la dernière pesée, la courbe et la tendance du mois.
struct WeightWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: FadioShared.WidgetKind.weight,
                            provider: FileProvider<WeightWidgetSnapshot>(sample: { .sample }, file: { WeightWidgetSnapshot.file(in: $0) })) { entry in
            WeightWidgetView(entry: entry)
                .themedWidget()
        }
        .configurationDisplayName("surfaces.widget.weight.name")
        .description("surfaces.widget.weight.description")
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryRectangular])
    }
}

extension WeightWidgetSnapshot {
    static var sample: WeightWidgetSnapshot {
        let today = DayKey(date: .now, timeZone: .current)
        let values = [75.4, 75.1, 75.3, 74.8, 74.9, 74.5, 74.6, 74.1, 74.2, 73.9]
        let points = values.enumerated().map { WeightPoint(day: today.adding(days: -27 + $0.offset * 3), kg: $0.element) }
        return WeightWidgetSnapshot(points: points, targetKg: 72, timeZoneID: TimeZone.current.identifier)
    }
}

struct WeightWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: FileEntry<WeightWidgetSnapshot>

    var body: some View {
        Group {
            if let snapshot = entry.value, let latest = snapshot.visible(at: entry.date).last {
                switch family {
                case .systemMedium: WeightMedium(snapshot: snapshot, latest: latest, date: entry.date)
                case .accessoryRectangular: WeightLock(snapshot: snapshot, latest: latest, date: entry.date)
                default: WeightSmall(snapshot: snapshot, latest: latest, date: entry.date)
                }
            } else if entry.value != nil {
                WidgetMessage(titleKey: "surfaces.widget.weight.title", messageKey: "surfaces.widget.weight.empty", mascot: .tip)
            } else {
                WidgetMessage(titleKey: "surfaces.widget.empty.title", messageKey: "surfaces.widget.weight.signedOut")
            }
        }
        .widgetURL(DeepLink.weight.url)
    }
}

/// « −1,4 kg en 27 jours ». Ni vert ni rouge : perdre n'est pas toujours le but.
private struct WeightChange: View {
    let change: WeightWidgetSnapshot.Change

    var body: some View {
        Text("surfaces.widget.weight.change \(WidgetFormat.signedKilograms(change.kg)) \(change.days)")
            .lineLimit(1)
            .minimumScaleFactor(0.7)
    }
}

private struct WeightValue: View {
    let latest: WeightPoint

    var body: some View {
        Text(verbatim: WidgetFormat.kilograms(latest.kg))
            .font(.system(.title2, design: .rounded).weight(.black))
            .monospacedDigit()
            .foregroundStyle(WidgetPalette.ink)
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .widgetAccentable()
            .rollingNumber(latest.kg)
    }
}

struct WeightSmall: View {
    let snapshot: WeightWidgetSnapshot
    let latest: WeightPoint
    let date: Date

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            WidgetHeader(titleKey: "surfaces.widget.weight.title", systemImage: "scalemass.fill", color: WidgetPalette.violetText)
            WeightValue(latest: latest)
                .padding(.top, 4)
            if let change = snapshot.change(at: date) {
                WeightChange(change: change)
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(WidgetPalette.ink2)
            }
            WeightTrend(points: snapshot.visible(at: date))
                .padding(.top, 6)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .accessibilityElement(children: .combine)
    }
}

struct WeightMedium: View {
    let snapshot: WeightWidgetSnapshot
    let latest: WeightPoint
    let date: Date

    var body: some View {
        HStack(spacing: 16) {
            VStack(alignment: .leading, spacing: 2) {
                WidgetHeader(titleKey: "surfaces.widget.weight.title", systemImage: "scalemass.fill", color: WidgetPalette.violetText)
                Spacer(minLength: 0)
                WeightValue(latest: latest)
                if let change = snapshot.change(at: date) {
                    WeightChange(change: change)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(WidgetPalette.ink2)
                }
                if let target = snapshot.targetKg, target > 0 {
                    Text("surfaces.widget.weight.target \(WidgetFormat.kilograms(target))")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(WidgetPalette.violetText)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                }
                Spacer(minLength: 0)
            }
            .frame(width: 124, alignment: .leading)
            WeightTrend(points: snapshot.visible(at: date))
                .padding(.vertical, 6)
        }
        .accessibilityElement(children: .combine)
    }
}

struct WeightLock: View {
    let snapshot: WeightWidgetSnapshot
    let latest: WeightPoint
    let date: Date

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            Label {
                Text(verbatim: WidgetFormat.kilograms(latest.kg))
                    .monospacedDigit()
            } icon: {
                Image(systemName: "scalemass.fill")
            }
            .font(.headline.weight(.heavy))
            .widgetAccentable()
            if let change = snapshot.change(at: date) {
                WeightChange(change: change)
                    .font(.caption2.weight(.semibold))
            }
            WeightCurve(points: snapshot.visible(at: date), color: .primary, lineWidth: 2)
                .frame(height: 18)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

/// La courbe ; avec une seule pesée, la mascotte dit ce qu'il manque au lieu d'un point perdu dans le vide.
struct WeightTrend: View {
    let points: [WeightPoint]

    var body: some View {
        if points.count > 1 {
            WeightCurve(points: points)
        } else {
            HStack(spacing: 8) {
                WidgetMascotImage(mascot: .tip, size: 44, symbol: "chart.xyaxis.line")
                Text("surfaces.widget.weight.more")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(WidgetPalette.ink2)
                    .lineLimit(4)
                    .minimumScaleFactor(0.8)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        }
    }
}

/// La courbe des pesées, chacune à sa date ; un point plein sur la dernière.
struct WeightCurve: View {
    let points: [WeightPoint]
    var color: Color = WidgetPalette.violet
    var lineWidth: CGFloat = 3

    var body: some View {
        GeometryReader { geometry in
            let spots = Self.positions(points, in: geometry.size, inset: lineWidth + 2)
            ZStack {
                Path { path in
                    guard let first = spots.first else { return }
                    path.move(to: first)
                    spots.dropFirst().forEach { path.addLine(to: $0) }
                }
                .stroke(color, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round, lineJoin: .round))
                if let last = spots.last {
                    Circle()
                        .fill(color)
                        .frame(width: lineWidth * 3, height: lineWidth * 3)
                        .position(last)
                }
            }
            .widgetAccentable()
        }
        .accessibilityHidden(true)
    }

    /// Une seule pesée, ou un poids stable : la courbe passe au milieu.
    static func positions(_ points: [WeightPoint], in size: CGSize, inset: CGFloat) -> [CGPoint] {
        guard let first = points.first, let last = points.last else { return [] }
        let low = points.map(\.kg).min() ?? 0, high = points.map(\.kg).max() ?? 0
        let span = Double(TodayDays.between(first.day, last.day))
        let width = max(size.width - inset * 2, 0), height = max(size.height - inset * 2, 0)
        return points.map { point in
            let x = span > 0 ? Double(TodayDays.between(first.day, point.day)) / span : 1
            let y = high > low ? (high - point.kg) / (high - low) : 0.5
            return CGPoint(x: inset + width * x, y: inset + height * y)
        }
    }
}

// MARK: Semaine sport

/// Widget Semaine sport (petit, moyen, écran verrouillé) : les séances faites et prévues, et la série de semaines.
struct SportWeekWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: FadioShared.WidgetKind.week,
                            provider: FileProvider<SportWeekSnapshot>(sample: { .sample }, file: { SportWeekSnapshot.file(in: $0) })) { entry in
            SportWeekView(entry: entry)
                .themedWidget()
        }
        .configurationDisplayName("surfaces.widget.week.name")
        .description("surfaces.widget.week.description")
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryRectangular])
    }
}

extension SportWeekSnapshot {
    static var sample: SportWeekSnapshot {
        let start = DayKey(date: .now, timeZone: .current).weekStart
        let plan: [(done: Int, planned: Int)] = [(1, 0), (0, 0), (1, 0), (0, 0), (0, 1), (0, 0), (0, 0)]
        return SportWeekSnapshot(weekStart: start, days: plan.enumerated().map {
            Day(day: start.adding(days: $0.offset), done: $0.element.done, planned: $0.element.planned)
        }, streakWeeks: 6, timeZoneID: TimeZone.current.identifier)
    }
}

struct SportWeekView: View {
    @Environment(\.widgetFamily) private var family
    let entry: FileEntry<SportWeekSnapshot>

    var body: some View {
        Group {
            if let week = entry.value?.current(at: entry.date) {
                let today = week.today(at: entry.date)
                switch family {
                case .systemMedium: SportWeekMedium(week: week, today: today)
                case .accessoryRectangular: SportWeekLock(week: week, today: today)
                default: SportWeekSmall(week: week, today: today)
                }
            } else {
                WidgetMessage(titleKey: "surfaces.widget.empty.title", messageKey: "surfaces.widget.week.signedOut", mascot: .lift)
            }
        }
        .widgetURL(DeepLink.training.url)
    }
}

/// « 2/3 » s'il reste des séances prévues, sinon « 3 ».
private struct SportWeekCount: View {
    let week: SportWeekSnapshot

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 1) {
            Text(week.doneCount, format: .number)
                .font(.system(.largeTitle, design: .rounded).weight(.black))
                .foregroundStyle(WidgetPalette.ink)
                .rollingNumber(Double(week.doneCount))
            if week.totalCount > week.doneCount {
                Text(verbatim: "/\(week.totalCount)")
                    .font(.system(.title3, design: .rounded).weight(.heavy))
                    .foregroundStyle(WidgetPalette.ink2)
            }
        }
        .monospacedDigit()
        .widgetAccentable()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("surfaces.widget.week.a11y \(week.doneCount) \(week.totalCount)"))
    }
}

/// « 6 semaines d'affilée » ; une invitation tant qu'il n'y a pas de série.
private struct SportWeekStreak: View {
    let week: SportWeekSnapshot

    var body: some View {
        if week.streakWeeks > 1 {
            Label("surfaces.widget.week.streak \(week.streakWeeks)", systemImage: "flame.fill")
        } else if week.doneCount == 0 {
            Text("surfaces.widget.week.none")
        }
    }
}

/// Un trophée quand tout ce qui était prévu est fait, l'haltère sinon.
private struct SportWeekMascot: View {
    let week: SportWeekSnapshot
    let size: CGFloat

    var body: some View {
        WidgetMascotImage(mascot: week.doneCount > 0 && week.doneCount >= week.totalCount ? .celebrate : .lift, size: size)
    }
}

struct SportWeekSmall: View {
    let week: SportWeekSnapshot
    let today: DayKey

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .top, spacing: 4) {
                WidgetHeader(titleKey: "surfaces.widget.week.title", systemImage: "dumbbell.fill", color: WidgetPalette.violetText)
                Spacer(minLength: 0)
                SportWeekMascot(week: week, size: 38)
            }
            Spacer(minLength: 0)
            SportWeekCount(week: week)
            SportWeekStreak(week: week)
                .font(.caption2.weight(.semibold))
                .foregroundStyle(WidgetPalette.ink2)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            Spacer(minLength: 0)
            HStack(spacing: 4) {
                ForEach(week.days) { day in
                    SportDayMark(day: day, isToday: day.day == today, showsCheck: false)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }
}

struct SportWeekMedium: View {
    let week: SportWeekSnapshot
    let today: DayKey

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .center) {
                WidgetHeader(titleKey: "surfaces.widget.week.title", systemImage: "dumbbell.fill", color: WidgetPalette.violetText)
                Spacer(minLength: 8)
                SportWeekStreak(week: week)
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(WidgetPalette.ink2)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
            HStack {
                SportWeekCount(week: week)
                Spacer(minLength: 0)
                SportWeekMascot(week: week, size: 42)
            }
            HStack(spacing: 8) {
                ForEach(Array(week.days.enumerated()), id: \.element.id) { index, day in
                    VStack(spacing: 4) {
                        SportDayMark(day: day, isToday: day.day == today, showsCheck: true)
                            .frame(maxHeight: 34)
                        Text(verbatim: Self.letters[index])
                            .font(.caption2.weight(day.day == today ? .black : .semibold))
                            .foregroundStyle(day.day == today ? WidgetPalette.violetText : WidgetPalette.ink2)
                    }
                    .frame(maxWidth: .infinity)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }

    /// L, M, M, J, V, S, D dans la langue de l'iPhone (le calendrier d'Apple commence le dimanche).
    static var letters: [String] {
        let symbols = Calendar.current.veryShortStandaloneWeekdaySymbols
        guard symbols.count == 7 else { return Array(repeating: "", count: 7) }
        return Array(symbols[1...]) + [symbols[0]]
    }
}

struct SportWeekLock: View {
    let week: SportWeekSnapshot
    let today: DayKey

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Label("surfaces.widget.week.lock \(week.doneCount)", systemImage: "dumbbell.fill")
                .font(.headline.weight(.heavy))
                .minimumScaleFactor(0.7)
                .widgetAccentable()
            HStack(spacing: 4) {
                ForEach(week.days) { day in
                    Circle()
                        .fill(Color.primary.opacity(day.done > 0 ? 1 : 0.2))
                        .overlay { if day.done == 0, day.planned > 0 || day.day == today { Circle().strokeBorder(Color.primary, lineWidth: 1.5) } }
                }
            }
            .frame(height: 14)
            .accessibilityHidden(true)
        }
        .lineLimit(1)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Un jour : plein si une séance est faite, cerclé si elle est prévue, discret sinon.
struct SportDayMark: View {
    let day: SportWeekSnapshot.Day
    let isToday: Bool
    let showsCheck: Bool

    var body: some View {
        ZStack {
            Circle().fill(day.done > 0 ? WidgetPalette.violet : WidgetPalette.track)
            if day.done == 0, day.planned > 0 {
                Circle().strokeBorder(WidgetPalette.violet, lineWidth: 2)
            } else if day.done == 0, isToday {
                Circle().strokeBorder(WidgetPalette.ink2.opacity(0.5), lineWidth: 1.5)
            }
            if showsCheck, day.done > 0 {
                Image(systemName: "checkmark")
                    .font(.caption.weight(.black))
                    .foregroundStyle(Color.white)
            }
        }
        .widgetAccentable(day.done > 0)
        .animation(WidgetMotion.fill, value: day)
        .accessibilityHidden(true)
    }
}
