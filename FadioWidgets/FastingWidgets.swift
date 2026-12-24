import ActivityKit
import AppIntents
import SwiftUI
import WidgetKit
import FadioFeatures

/// Le jeûne en direct sur l'écran verrouillé et dans la Dynamic Island : le temps restant, qui avance seul.
struct FastingLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: FastingActivityAttributes.self) { context in
            FastingLockScreenView(session: context.state, isReached: context.isReached)
                .padding(.horizontal, 14)
                .padding(.vertical, 12)
                .widgetTheme()
                .activityBackgroundTint(WidgetTheme.color(LivePalette.background))
                .activitySystemActionForegroundColor(WidgetTheme.color(LivePalette.ink))
                .widgetURL(DeepLink.screen(.fasting).url)
        } dynamicIsland: { context in
            let session = context.state
            let reached = context.isReached
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Label {
                        Text(verbatim: session.plan.rawValue)
                    } icon: {
                        FastingSymbol(isReached: reached)
                    }
                    .font(.headline.weight(.heavy))
                    .islandColors()
                }
                DynamicIslandExpandedRegion(.trailing) {
                    Text(session.targetEnd, style: .time)
                        .font(.headline.monospacedDigit())
                        .foregroundStyle(.secondary)
                        .islandColors()
                }
                DynamicIslandExpandedRegion(.bottom) {
                    VStack(spacing: 8) {
                        FastingHeadline(session: session, isReached: reached)
                        if reached {
                            FastingEndButton()
                        } else {
                            FastingBar(session: session, isReached: false)
                        }
                    }
                    .islandColors()
                }
            } compactLeading: {
                FastingSymbol(isReached: reached)
                    .islandColors()
                    .accessibilityLabel(Text("surfaces.widget.fasting.name"))
            } compactTrailing: {
                Group {
                    if reached {
                        Image(systemName: "checkmark").foregroundStyle(LivePalette.success)
                            .accessibilityLabel(Text("surfaces.fasting.reached"))
                    } else {
                        FastingCountdown(end: session.targetEnd)
                            .font(.caption2.monospacedDigit().weight(.bold))
                            .frame(maxWidth: 58)
                    }
                }
                .islandColors()
            } minimal: {
                FastingSymbol(isReached: reached)
                    .islandColors()
            }
            .widgetURL(DeepLink.screen(.fasting).url)
            .keylineTint(LivePalette.violet)
        }
    }
}

extension ActivityViewContext where Attributes == FastingActivityAttributes {
    /// L'activité devient périmée à l'heure visée : iOS la redessine même si l'app dort.
    var isReached: Bool { isStale || state.isGoalReached(at: .now) }
}

struct FastingSymbol: View {
    let isReached: Bool

    var body: some View {
        if isReached {
            Image(systemName: "checkmark.seal.fill").foregroundStyle(LivePalette.success)
        } else {
            Image(systemName: "moon.fill").foregroundStyle(LivePalette.violet)
        }
    }
}

/// « 03:12:45 », qui descend seul.
struct FastingCountdown: View {
    let end: Date

    var body: some View {
        let now = Date.now
        Text(timerInterval: now...max(now, end), countsDown: true)
            .multilineTextAlignment(.trailing)
    }
}

/// La progression, qui avance seule elle aussi.
struct FastingBar: View {
    let session: FastingSession
    let isReached: Bool

    var body: some View {
        Group {
            if isReached {
                ProgressView(value: 1)
            } else {
                ProgressView(timerInterval: session.start...session.targetEnd, countsDown: false) {
                    EmptyView()
                } currentValueLabel: {
                    EmptyView()
                }
            }
        }
        .progressViewStyle(.linear)
        .tint(isReached ? LivePalette.success : LivePalette.violet)
        .accessibilityHidden(true)
    }
}

/// « Encore 03:12:45 », ou « Objectif atteint ».
struct FastingHeadline: View {
    let session: FastingSession
    let isReached: Bool

    var body: some View {
        if isReached {
            Text("surfaces.fasting.reached")
                .font(.title3.weight(.black))
                .foregroundStyle(LivePalette.ink)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .frame(maxWidth: .infinity, alignment: .leading)
        } else {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text("surfaces.fasting.remaining")
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(LivePalette.secondary)
                Spacer(minLength: 0)
                FastingCountdown(end: session.targetEnd)
                    .font(.title.monospacedDigit().weight(.black))
                    .foregroundStyle(LivePalette.ink)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
            .accessibilityElement(children: .combine)
        }
    }
}

struct FastingEndButton: View {
    var body: some View {
        Button(intent: SurfaceEndFastIntent()) {
            WideLabel(titleKey: "surfaces.fasting.end", symbol: "fork.knife", fill: LivePalette.violetFill, ink: .white)
        }
        .font(.caption.weight(.heavy))
        .buttonStyle(.plain)
    }
}

struct FastingLockScreenView: View {
    let session: FastingSession
    let isReached: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                FastingSymbol(isReached: isReached)
                    .accessibilityHidden(true)
                Text("surfaces.fasting.title \(session.plan.rawValue)")
                    .foregroundStyle(LivePalette.ink)
                Spacer(minLength: 4)
            }
            .font(.caption.weight(.heavy))
            FastingHeadline(session: session, isReached: isReached)
            FastingBar(session: session, isReached: isReached)
            if isReached {
                FastingEndButton()
            } else {
                HStack {
                    Text(session.start, style: .time)
                    Spacer(minLength: 0)
                    Text(session.targetEnd, style: .time)
                }
                .font(.caption2.weight(.bold).monospacedDigit())
                .foregroundStyle(LivePalette.secondary)
                .accessibilityHidden(true)
            }
        }
    }
}

// MARK: Widget

/// Widget Jeûne (petit, écran verrouillé) : il montre tout le jeûne, alors qu'iOS limite une activité en direct à 8 heures.
struct FastingWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: FadioShared.WidgetKind.fasting, provider: FastingProvider()) { entry in
            FastingWidgetView(entry: entry)
                .themedWidget()
        }
        .configurationDisplayName("surfaces.widget.fasting.name")
        .description("surfaces.widget.fasting.description")
        .supportedFamilies([.systemSmall, .accessoryRectangular, .accessoryCircular])
    }
}

struct FastingEntry: TimelineEntry {
    let date: Date
    /// Nil : pas connecté, ou l'app n'a pas encore été ouverte.
    let snapshot: FastingWidgetSnapshot?

    static var sample: FastingEntry {
        FastingEntry(date: .now, snapshot: .init(session: FastingSession(start: .now.addingTimeInterval(-11.5 * 3_600), plan: .sixteenEight)))
    }
}

struct FastingProvider: TimelineProvider {
    func placeholder(in context: Context) -> FastingEntry { .sample }

    func getSnapshot(in context: Context, completion: @escaping (FastingEntry) -> Void) {
        completion(context.isPreview ? .sample : FastingEntry(date: .now, snapshot: Self.load()))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<FastingEntry>) -> Void) {
        let snapshot = Self.load()
        completion(Timeline(entries: Self.dates(for: snapshot?.session, from: .now).map { FastingEntry(date: $0, snapshot: snapshot) }, policy: .never))
    }

    /// Le chrono avance seul ; l'anneau, lui, est redessiné tous les quarts d'heure, puis à l'heure visée.
    static func dates(for session: FastingSession?, from now: Date) -> [Date] {
        guard let session, session.targetEnd > now else { return [now] }
        return Array(stride(from: now, to: session.targetEnd, by: 15 * 60)) + [session.targetEnd]
    }

    private static func load() -> FastingWidgetSnapshot? {
        FadioShared.containerURL.flatMap { FastingWidgetSnapshot.file(in: $0).load() }
    }
}

struct FastingWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: FastingEntry

    var body: some View {
        Group {
            switch family {
            case .accessoryRectangular: FastingLock(session: entry.snapshot?.session, date: entry.date)
            case .accessoryCircular: FastingCircle(session: entry.snapshot?.session, date: entry.date)
            default:
                if let snapshot = entry.snapshot {
                    FastingSmall(snapshot: snapshot, date: entry.date)
                } else {
                    WidgetMessage(titleKey: "surfaces.widget.empty.title", messageKey: "surfaces.widget.fasting.signedOut", mascot: .rest)
                }
            }
        }
        .widgetURL(DeepLink.screen(.fasting).url)
    }
}

struct FastingSmall: View {
    let snapshot: FastingWidgetSnapshot
    let date: Date

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            WidgetHeader(titleKey: "surfaces.widget.fasting.name", systemImage: "moon.fill", color: WidgetPalette.violetText)
            if let session = snapshot.session {
                running(session, isReached: session.isGoalReached(at: date))
            } else {
                Spacer(minLength: 0)
                HStack(spacing: 4) {
                    Text(verbatim: snapshot.plan.rawValue)
                        .font(.system(.title, design: .rounded).weight(.black))
                        .foregroundStyle(WidgetPalette.ink)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                    Spacer(minLength: 0)
                    WidgetMascotImage(mascot: .rest, size: 44)
                }
                Text("surfaces.fasting.idle")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(WidgetPalette.ink2)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                Spacer(minLength: 0)
                Button(intent: SurfaceStartFastIntent()) {
                    WideLabel(titleKey: "surfaces.fasting.start", symbol: "play.fill", fill: LivePalette.violetFill, ink: .white)
                }
                .font(.caption.weight(.heavy))
                .buttonStyle(.plain)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private func running(_ session: FastingSession, isReached: Bool) -> some View {
        if isReached {
            Spacer(minLength: 0)
            WidgetMascotImage(mascot: .celebrate, size: 46, symbol: "checkmark.seal.fill")
            Text("surfaces.fasting.reached")
                .font(.headline.weight(.heavy))
                .foregroundStyle(WidgetPalette.ink)
                .lineLimit(2)
                .minimumScaleFactor(0.8)
            Spacer(minLength: 0)
            FastingEndButton()
        } else {
            ZStack {
                WidgetRing(fraction: session.progress(at: date), color: WidgetPalette.violet, lineWidth: 9)
                VStack(spacing: 0) {
                    FastingCountdown(end: session.targetEnd)
                        .font(.system(.subheadline, design: .rounded).weight(.black))
                        .monospacedDigit()
                        .foregroundStyle(WidgetPalette.ink)
                        .multilineTextAlignment(.center)
                        .widgetAccentable()
                    Text(session.targetEnd, style: .time)
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(WidgetPalette.ink2)
                }
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .padding(.horizontal, 14)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .accessibilityElement(children: .combine)
        }
    }
}

/// Écran verrouillé, rectangle.
struct FastingLock: View {
    let session: FastingSession?
    let date: Date

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            if let session {
                Label("surfaces.fasting.title \(session.plan.rawValue)", systemImage: "moon.fill")
                    .font(.caption.weight(.heavy))
                    .widgetAccentable()
                if session.isGoalReached(at: date) {
                    Text("surfaces.fasting.reached")
                        .font(.headline.weight(.heavy))
                        .minimumScaleFactor(0.7)
                } else {
                    FastingCountdown(end: session.targetEnd)
                        .font(.headline.monospacedDigit().weight(.heavy))
                        .multilineTextAlignment(.leading)
                }
                LockBar(fraction: session.progress(at: date))
            } else {
                Label("surfaces.widget.fasting.name", systemImage: "moon.fill")
                    .font(.caption.weight(.heavy))
                    .widgetAccentable()
                Text("surfaces.fasting.idle")
                    .font(.caption.weight(.semibold))
            }
        }
        .lineLimit(1)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

/// Écran verrouillé, rond : la part du jeûne faite.
struct FastingCircle: View {
    let session: FastingSession?
    let date: Date

    var body: some View {
        if let session {
            Gauge(value: session.progress(at: date)) {
                Image(systemName: "moon.fill")
            } currentValueLabel: {
                if session.isGoalReached(at: date) {
                    Image(systemName: "checkmark")
                } else {
                    Text(session.progress(at: date), format: .percent.precision(.fractionLength(0)))
                        .minimumScaleFactor(0.6)
                }
            }
            .gaugeStyle(.accessoryCircular)
            .widgetAccentable()
            .accessibilityLabel(Text("surfaces.widget.fasting.name"))
        } else {
            ZStack {
                AccessoryWidgetBackground()
                Image(systemName: "moon.fill")
                    .font(.title3)
                    .accessibilityLabel(Text("surfaces.widget.fasting.name"))
            }
        }
    }
}
