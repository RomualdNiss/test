import AppIntents
import SwiftUI
import WidgetKit
import FadioFeatures

/// Widget Séance (petit, moyen, écran verrouillé) : la séance en cours avec « Série faite » ; sinon la prochaine, avec « Commencer ».
struct WorkoutWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: FadioShared.WidgetKind.workout, provider: WorkoutProvider()) { entry in
            WorkoutWidgetView(entry: entry)
                .themedWidget {
                    ZStack {
                        WidgetPalette.surface
                        WidgetPalette.violet.opacity(entry.live == nil ? 0 : 0.10)
                    }
                    .animation(WidgetMotion.fill, value: entry.live == nil)
                }
        }
        .configurationDisplayName("surfaces.widget.workout.name")
        .description("surfaces.widget.workout.description")
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryRectangular, .accessoryCircular, .accessoryInline])
    }
}

struct WorkoutEntry: TimelineEntry {
    let date: Date
    var sessionName: String?
    var live: LiveSessionCard?
    var next: NextWorkout?
    /// Faux tant que l'app n'a rien déposé (pas connecté, première installation).
    var hasData = true

    static var sample: WorkoutEntry {
        let card = LiveSessionCard(title: String(localized: "surfaces.widget.workout.sample.exercise"),
                                   detail: String(localized: "surfaces.widget.workout.sample.detail"),
                                   completedSets: 7, totalSets: 16, clockStart: .now.addingTimeInterval(-23 * 60),
                                   pills: [.init(letter: "A", isDone: true, isCurrent: false), .init(letter: "B", isDone: false, isCurrent: true),
                                           .init(letter: "C", isDone: false, isCurrent: false)],
                                   roundNumber: 2, roundTotal: 4, reps: 10)
        return WorkoutEntry(date: .now, sessionName: "Push", live: card)
    }
}

/// Lit la séance déposée par l'app ; prévoit le passage à « à toi » à la fin du repos, et celui de minuit.
struct WorkoutProvider: TimelineProvider {
    func placeholder(in context: Context) -> WorkoutEntry { .sample }

    func getSnapshot(in context: Context, completion: @escaping (WorkoutEntry) -> Void) {
        completion(context.isPreview ? .sample : Self.entry(from: Self.load(), at: .now))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<WorkoutEntry>) -> Void) {
        let now = Date()
        let snapshot = Self.load()
        var entries = [Self.entry(from: snapshot, at: now)]
        if let card = snapshot?.live, let end = card.restEndsAt, card.isResting(at: now) {
            entries.append(Self.entry(from: snapshot, at: end))
        } else if snapshot?.live == nil {
            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = snapshot?.timeZoneID.flatMap(TimeZone.init(identifier:)) ?? .current
            if let midnight = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: now)) {
                entries.append(Self.entry(from: snapshot, at: midnight))
            }
        }
        // L'app redessine le widget à chaque série ; ceci n'est qu'un filet de sécurité.
        completion(Timeline(entries: entries, policy: .after(now.addingTimeInterval(60 * 60))))
    }

    private static func load() -> WorkoutWidgetSnapshot? {
        FadioShared.containerURL.flatMap { WorkoutWidgetStore(directory: $0).load() }
    }

    static func entry(from snapshot: WorkoutWidgetSnapshot?, at date: Date) -> WorkoutEntry {
        guard let snapshot else { return WorkoutEntry(date: date, hasData: false) }
        let card = snapshot.live.map { $0.isResting(at: date) ? $0 : $0.withoutRest }
        return WorkoutEntry(date: date, sessionName: snapshot.sessionName, live: card, next: snapshot.next(at: date))
    }
}

struct WorkoutWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: WorkoutEntry

    var body: some View {
        switch family {
        case .accessoryRectangular, .accessoryCircular, .accessoryInline:
            WorkoutLock(entry: entry, family: family)
                .widgetURL(entry.live == nil ? DeepLink.training.url : DeepLink.resumeWorkout.url)
        default:
            home
        }
    }

    @ViewBuilder
    private var home: some View {
        if let card = entry.live {
            Group {
                if family == .systemMedium {
                    LiveMedium(sessionName: entry.sessionName ?? "", card: card, date: entry.date)
                } else {
                    LiveSmall(card: card, date: entry.date)
                }
            }
            .widgetURL(DeepLink.resumeWorkout.url)
        } else {
            NextWorkoutView(next: entry.next, hasData: entry.hasData, isWide: family == .systemMedium)
                .widgetURL(DeepLink.training.url)
        }
    }
}

/// Écran verrouillé : la séance en cours (exercice, série, repos), sinon la prochaine.
struct WorkoutLock: View {
    let entry: WorkoutEntry
    let family: WidgetFamily

    private var upcoming: NextWorkoutView { NextWorkoutView(next: entry.next, hasData: entry.hasData, isWide: false) }

    var body: some View {
        switch family {
        case .accessoryInline:
            Label {
                Text(verbatim: entry.live?.title ?? upcoming.title)
            } icon: {
                Image(systemName: "dumbbell.fill")
            }
        case .accessoryCircular:
            if let card = entry.live {
                Gauge(value: min(max(card.fraction, 0), 1)) {
                    Image(systemName: "dumbbell.fill")
                } currentValueLabel: {
                    Text(verbatim: "\(card.completedSets)/\(card.totalSets)")
                        .minimumScaleFactor(0.5)
                }
                .gaugeStyle(.accessoryCircular)
                .widgetAccentable()
                .accessibilityLabel(Text("surfaces.activity.sets \(card.completedSets) \(card.totalSets)"))
            } else {
                ZStack {
                    AccessoryWidgetBackground()
                    Image(systemName: "dumbbell.fill")
                        .font(.title3)
                        .accessibilityLabel(Text(verbatim: upcoming.title))
                }
            }
        default:
            if let card = entry.live { live(card) } else { next }
        }
    }

    private func live(_ card: LiveSessionCard) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 4) {
                Text(verbatim: card.title)
                    .font(.headline)
                    .widgetAccentable()
                Spacer(minLength: 2)
                if let round = card.roundNumber, let total = card.roundTotal {
                    Text(verbatim: "\(round)/\(total)")
                        .font(.caption2.weight(.bold).monospacedDigit())
                        .accessibilityLabel(Text("surfaces.activity.round \(round) \(total)"))
                }
            }
            WorkoutCardDetail(card: card)
                .font(.caption)
            if card.cardio != nil {
                WorkoutClock(card: card)
                    .font(.headline.weight(.heavy).monospacedDigit())
            } else if let end = card.restEndsAt, card.isResting(at: entry.date) {
                HStack(spacing: 4) {
                    Image(systemName: "timer")
                    Text("surfaces.activity.rest")
                    Text(timerInterval: entry.date...max(entry.date, end), countsDown: true)
                        .monospacedDigit()
                }
                .font(.caption.weight(.heavy))
            } else {
                LockBar(fraction: card.fraction)
            }
        }
        .lineLimit(1)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    private var next: some View {
        VStack(alignment: .leading, spacing: 1) {
            Label(entry.next?.isDoneToday == true ? LocalizedStringKey("surfaces.widget.workout.nextTime")
                                                  : LocalizedStringKey("surfaces.widget.workout.today"),
                  systemImage: "dumbbell.fill")
                .font(.caption2.weight(.heavy))
            Text(verbatim: upcoming.title)
                .font(.headline)
                .widgetAccentable()
            Text(verbatim: upcoming.detail)
                .font(.caption)
                .minimumScaleFactor(0.8)
        }
        .lineLimit(1)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

/// Le compte à rebours du repos, tenu par iOS.
private struct RestCountdown: View {
    let end: Date
    let from: Date

    var body: some View {
        Text(timerInterval: from...max(from, end), countsDown: true)
            .monospacedDigit()
            .foregroundStyle(WidgetPalette.coral)
            .lineLimit(1)
            .minimumScaleFactor(0.6)
            .widgetAccentable()
    }
}

struct LiveSmall: View {
    let card: LiveSessionCard
    let date: Date

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            if let pills = card.pills, !pills.isEmpty {
                HStack(spacing: 4) {
                    RoundPills(pills: Array(pills.prefix(4)), size: 20, idle: WidgetPalette.track, idleText: WidgetPalette.ink2)
                    Spacer(minLength: 0)
                    if let round = card.roundNumber, let total = card.roundTotal {
                        Text(verbatim: "\(round)/\(total)")
                            .font(.caption2.weight(.heavy).monospacedDigit())
                            .foregroundStyle(WidgetPalette.ink2)
                            .accessibilityLabel(Text("surfaces.activity.round \(round) \(total)"))
                    }
                }
            } else {
                WidgetHeader(titleKey: "surfaces.widget.workout.title", systemImage: card.activitySymbol, color: WidgetPalette.violetText)
            }
            Spacer(minLength: 0)
            if let end = card.restEndsAt, card.isResting(at: date) {
                RestCountdown(end: end, from: date)
                    .font(.system(.title, design: .rounded).weight(.black))
            } else if card.cardio != nil {
                WorkoutClock(card: card)
                    .font(.system(.title, design: .rounded).weight(.black).monospacedDigit())
                    .foregroundStyle(WidgetPalette.ink)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
            }
            Text(verbatim: card.title)
                .font(.subheadline.weight(.heavy))
                .foregroundStyle(WidgetPalette.ink)
                .lineLimit(card.isResting(at: date) ? 1 : 2)
                .minimumScaleFactor(0.8)
            WorkoutCardDetail(card: card)
                .font(.caption2.weight(.semibold))
                .foregroundStyle(WidgetPalette.ink2)
                .lineLimit(2)
                .minimumScaleFactor(0.8)
            Spacer(minLength: 0)
            primaryButton
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private var primaryButton: some View {
        Group {
            if card.isPaused {
                Button(intent: SurfaceTogglePauseIntent()) {
                    WideLabel(titleKey: "surfaces.activity.resume", symbol: "play.fill", fill: LivePalette.violetFill, ink: .white)
                }
            } else if card.isResting(at: date) {
                Button(intent: SurfaceSkipRestIntent()) {
                    WideLabel(titleKey: "surfaces.activity.skipRest", symbol: "forward.end.fill", fill: LivePalette.violetFill, ink: .white)
                }
            } else if card.reps != nil {
                Button(intent: SurfaceCompleteSetIntent()) {
                    WideLabel(titleKey: "surfaces.activity.completeSet", symbol: "checkmark", fill: LivePalette.success, ink: LivePalette.background)
                }
            }
        }
        .font(.caption.weight(.heavy))
        .buttonStyle(.plain)
    }
}

struct LiveMedium: View {
    let sessionName: String
    let card: LiveSessionCard
    let date: Date

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: card.activitySymbol)
                    .foregroundStyle(WidgetPalette.violet)
                    .accessibilityHidden(true)
                Text(verbatim: sessionName)
                    .foregroundStyle(WidgetPalette.ink)
                    .lineLimit(1)
                if let round = card.roundNumber, let total = card.roundTotal {
                    Text("surfaces.activity.round \(round) \(total)")
                        .foregroundStyle(WidgetPalette.ink2)
                        .lineLimit(1)
                }
                Spacer(minLength: 4)
                WorkoutClock(card: card)
                    .monospacedDigit()
                    .foregroundStyle(WidgetPalette.ink2)
                    .multilineTextAlignment(.trailing)
                    .frame(maxWidth: 70, alignment: .trailing)
            }
            .font(.caption.weight(.heavy))
            HStack(spacing: 10) {
                if let pills = card.pills, !pills.isEmpty {
                    RoundPills(pills: Array(pills.prefix(4)), size: 24, idle: WidgetPalette.track, idleText: WidgetPalette.ink2)
                }
                VStack(alignment: .leading, spacing: 1) {
                    Text(verbatim: card.title)
                        .font(.headline.weight(.heavy))
                        .foregroundStyle(WidgetPalette.ink)
                    WorkoutCardDetail(card: card)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(WidgetPalette.ink2)
                }
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                Spacer(minLength: 0)
                if let end = card.restEndsAt, card.isResting(at: date) {
                    RestCountdown(end: end, from: date)
                        .font(.system(.title2, design: .rounded).weight(.black))
                        .multilineTextAlignment(.trailing)
                        .frame(maxWidth: 80, alignment: .trailing)
                }
            }
            Spacer(minLength: 0)
            WorkoutActivityButtons(card: card, date: date, neutral: WidgetPalette.violet.opacity(0.16), ink: WidgetPalette.ink)
            if let start = card.cardio?.goalStartedAt, let end = card.cardio?.goalEndsAt {
                WorkoutGoalBar(start: start, end: end)
            } else {
                WorkoutSetsBar(fraction: card.fraction, track: WidgetPalette.track)
            }
        }
    }
}

/// Hors séance : la prochaine, et le bouton qui l'ouvre.
struct NextWorkoutView: View {
    let next: NextWorkout?
    let hasData: Bool
    let isWide: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .top) {
                WidgetHeader(titleKey: next?.isDoneToday == true ? "surfaces.widget.workout.nextTime" : "surfaces.widget.workout.today",
                             systemImage: "dumbbell.fill", color: WidgetPalette.violetText)
                Spacer(minLength: 0)
                WidgetMascotImage(mascot: next?.isDoneToday == true ? .celebrate : .letsgo, size: isWide ? 56 : 34)
            }
            if !isWide { Spacer(minLength: 0) }
            Text(verbatim: title)
                .font(.system(isWide ? .title2 : .headline, design: .rounded).weight(.black))
                .foregroundStyle(WidgetPalette.ink)
                .lineLimit(isWide ? 1 : 2)
                .minimumScaleFactor(0.7)
                .widgetAccentable()
            Text(verbatim: detail)
                .font(.caption.weight(.semibold))
                .foregroundStyle(WidgetPalette.ink2)
                .lineLimit(isWide ? 1 : 2)
                .minimumScaleFactor(0.8)
            Spacer(minLength: 0)
            Button(intent: SurfaceStartWorkoutIntent()) {
                WideLabel(titleKey: "surfaces.widget.workout.start", symbol: "play.fill", fill: LivePalette.violetFill, ink: .white)
            }
            .font(.caption.weight(.heavy))
            .buttonStyle(.plain)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    var title: String {
        next?.name ?? String(localized: "surfaces.widget.workout.free")
    }

    var detail: String {
        if !hasData { return String(localized: "surfaces.widget.workout.open") }
        if next?.isDoneToday == true {
            if let done = next?.doneTodayName { return String(localized: "surfaces.widget.workout.doneNamed \(done)") }
            return String(localized: "surfaces.widget.workout.done")
        }
        if let exercises = next?.exerciseCount {
            if let sets = next?.setCount { return String(localized: "surfaces.widget.workout.counts \(exercises) \(sets)") }
            return String(localized: "surfaces.widget.workout.exercises \(exercises)")
        }
        return String(localized: "surfaces.widget.workout.ready")
    }
}
