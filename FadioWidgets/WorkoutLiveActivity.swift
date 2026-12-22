import ActivityKit
import AppIntents
import SwiftUI
import WidgetKit
import FadioFeatures

/// La séance en direct sur l'écran verrouillé et dans la Dynamic Island.
/// L'app démarre, met à jour et termine l'activité ; les boutons passent par `WorkoutActivityBridge`.
/// iOS coupe ce qui dépasse 160 points de haut : garder l'ensemble compact.
struct WorkoutLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: WorkoutActivityAttributes.self) { context in
            WorkoutLockScreenView(sessionName: context.attributes.sessionName, card: context.shownState)
                .padding(.horizontal, 14)
                .padding(.vertical, 12)
                .activityBackgroundTint(LivePalette.background)
                .activitySystemActionForegroundColor(Color.white)
                .widgetURL(DeepLink.resumeWorkout.url)
        } dynamicIsland: { context in
            let card = context.shownState
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    if let pills = card.pills, !pills.isEmpty {
                        RoundPills(pills: pills, size: 22)
                    } else {
                        Image(systemName: "dumbbell.fill")
                            .font(.headline)
                            .foregroundStyle(LivePalette.violet)
                    }
                }
                DynamicIslandExpandedRegion(.trailing) {
                    RestOrClock(card: card)
                        .font(.headline.monospacedDigit().weight(.heavy))
                        .frame(maxWidth: 80, alignment: .trailing)
                }
                DynamicIslandExpandedRegion(.center) {
                    VStack(spacing: 1) {
                        Text(verbatim: card.title)
                            .font(.headline)
                            .lineLimit(1)
                        WorkoutCardDetail(card: card)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
                DynamicIslandExpandedRegion(.bottom) {
                    if card.summary == nil {
                        VStack(spacing: 6) {
                            WorkoutActivityButtons(card: card)
                            NextLine(card: card)
                        }
                    }
                }
            } compactLeading: {
                CompactLeading(card: card)
                    .accessibilityLabel(Text(verbatim: context.attributes.sessionName))
            } compactTrailing: {
                RestOrClock(card: card)
                    .font(.caption2.monospacedDigit().weight(.bold))
                    .frame(maxWidth: 52)
            } minimal: {
                Image(systemName: Self.minimalSymbolName(card))
                    .foregroundStyle(card.isResting(at: .now) ? LivePalette.coral : LivePalette.violet)
            }
            .widgetURL(DeepLink.resumeWorkout.url)
            .keylineTint(LivePalette.violet)
        }
    }
}

extension ActivityViewContext where Attributes == WorkoutActivityAttributes {
    /// L'état à dessiner : l'activité est périmée à la fin du repos (`staleDate`), le repos est alors fini
    /// même si l'app, suspendue, n'a pas encore envoyé de mise à jour.
    var shownState: LiveSessionCard { isStale ? state.withoutRest : state }
}

extension WorkoutLiveActivity {
    /// Symbole de la Dynamic Island minimale : minuteur pendant le repos.
    static func minimalSymbolName(_ card: LiveSessionCard) -> String {
        if card.summary != nil { return "checkmark" }
        return card.isResting(at: .now) ? "timer" : "dumbbell.fill"
    }
}

/// À gauche de la caméra : la lettre de l'exercice à faire dans un superset, sinon l'haltère.
private struct CompactLeading: View {
    let card: LiveSessionCard

    var body: some View {
        if let current = card.pills?.first(where: \.isCurrent), !card.isResting(at: .now) {
            RoundPills(pills: [current], size: 20)
        } else {
            Image(systemName: WorkoutLiveActivity.minimalSymbolName(card))
                .foregroundStyle(card.isResting(at: .now) ? LivePalette.coral : LivePalette.violet)
        }
    }
}

/// Repos en cours, sinon le chrono de la séance.
struct RestOrClock: View {
    let card: LiveSessionCard

    var body: some View {
        if let end = card.restEndsAt, card.isResting(at: .now) {
            Text(timerInterval: Date.now...end, countsDown: true)
                .foregroundStyle(LivePalette.coral)
                .multilineTextAlignment(.trailing)
        } else {
            WorkoutClock(card: card)
                .multilineTextAlignment(.trailing)
        }
    }
}

/// Le chrono de la séance, pauses déduites : arrêté sur sa durée pendant une pause et à la fin.
struct WorkoutClock: View {
    let card: LiveSessionCard

    var body: some View {
        if let summary = card.summary {
            Text(verbatim: WidgetFormat.clock(summary.durationSec))
        } else if card.isPaused {
            Text(verbatim: WidgetFormat.clock(card.pausedElapsed ?? 0))
        } else if let start = card.clockStart {
            Text(start, style: .timer)
        }
    }
}

/// Les exercices du tour : « A » coché, « B » en cours, « C » à venir.
struct RoundPills: View {
    let pills: [LiveSessionCard.Pill]
    var size: CGFloat = 24
    var idle: Color = Color.white.opacity(0.16)
    var idleText: Color = .white

    var body: some View {
        HStack(spacing: 4) {
            ForEach(pills) { pill in
                ZStack {
                    Circle().fill(pill.isDone ? LivePalette.success : pill.isCurrent ? LivePalette.violetFill : idle)
                    if pill.isDone {
                        Image(systemName: "checkmark")
                            .font(.system(size: size * 0.46, weight: .heavy))
                            .foregroundStyle(LivePalette.background)
                    } else {
                        Text(verbatim: pill.letter)
                            .font(.system(size: size * 0.52, weight: .heavy, design: .rounded))
                            .foregroundStyle(pill.isCurrent ? Color.white : idleText)
                    }
                }
                .frame(width: size, height: size)
                .widgetAccentable(pill.isCurrent || pill.isDone)
            }
        }
        .accessibilityHidden(true)
    }
}

/// « Série 2 sur 4 · 80 kg × 8 », ou le bilan une fois la séance finie.
struct WorkoutCardDetail: View {
    let card: LiveSessionCard

    var body: some View {
        if let summary = card.summary {
            if summary.volumeKg > 0 {
                Text("surfaces.activity.summary \(summary.sets) \(WidgetFormat.kilograms(summary.volumeKg.rounded()))")
            } else {
                Text("surfaces.activity.summary.sets \(summary.sets)")
            }
        } else {
            Text(verbatim: card.detail)
        }
    }
}

/// « Ensuite : Dips · 20 kg × 12 ».
struct NextLine: View {
    let card: LiveSessionCard

    var body: some View {
        if let next = card.next, card.summary == nil {
            Text("surfaces.activity.next \(next)")
                .font(.caption2.weight(.semibold))
                .foregroundStyle(LivePalette.secondary)
                .lineLimit(1)
        }
    }
}

struct WorkoutLockScreenView: View {
    let sessionName: String
    let card: LiveSessionCard

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: "dumbbell.fill")
                    .foregroundStyle(LivePalette.violet)
                    .accessibilityHidden(true)
                Text(verbatim: sessionName)
                    .foregroundStyle(Color.white)
                    .lineLimit(1)
                if let round = card.roundNumber, let total = card.roundTotal {
                    Text("surfaces.activity.round \(round) \(total)")
                        .foregroundStyle(LivePalette.secondary)
                        .lineLimit(1)
                        .layoutPriority(1)
                }
                Spacer(minLength: 4)
                if card.isPaused {
                    Image(systemName: "pause.fill")
                        .foregroundStyle(LivePalette.coral)
                        .accessibilityLabel(Text("surfaces.activity.paused"))
                }
                WorkoutClock(card: card)
                    .monospacedDigit()
                    .foregroundStyle(LivePalette.secondary)
                    .multilineTextAlignment(.trailing)
                    .frame(maxWidth: 70, alignment: .trailing)
            }
            .font(.caption.weight(.heavy))

            HStack(alignment: .center, spacing: 10) {
                if card.summary != nil {
                    Image(systemName: "checkmark.seal.fill")
                        .font(.title)
                        .foregroundStyle(LivePalette.success)
                        .accessibilityHidden(true)
                } else if let pills = card.pills, !pills.isEmpty {
                    // Au-delà de quatre exercices, le titre manquerait de place.
                    RoundPills(pills: Array(pills.prefix(4)), size: 26)
                }
                VStack(alignment: .leading, spacing: 1) {
                    Text(verbatim: card.title)
                        .font(.headline.weight(.heavy))
                        .foregroundStyle(Color.white)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                    WorkoutCardDetail(card: card)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(LivePalette.secondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                }
                Spacer(minLength: 0)
                if let end = card.restEndsAt, card.isResting(at: .now) {
                    VStack(alignment: .trailing, spacing: 0) {
                        Text("surfaces.activity.rest")
                            .font(.caption2.weight(.heavy))
                            .textCase(.uppercase)
                            .foregroundStyle(LivePalette.secondary)
                        Text(timerInterval: Date.now...end, countsDown: true)
                            .font(.title2.monospacedDigit().weight(.black))
                            .foregroundStyle(LivePalette.coral)
                            .multilineTextAlignment(.trailing)
                            .frame(maxWidth: 80, alignment: .trailing)
                    }
                    .accessibilityElement(children: .combine)
                }
            }

            if card.summary == nil {
                WorkoutActivityButtons(card: card)
                HStack(spacing: 8) {
                    WorkoutSetsBar(fraction: card.fraction)
                        .frame(width: card.next == nil ? nil : 70)
                    NextLine(card: card)
                    if card.next != nil { Spacer(minLength: 0) }
                }
                .accessibilityElement(children: .combine)
                .accessibilityLabel(Text("surfaces.activity.sets \(card.completedSets) \(card.totalSets)"))
                .accessibilityValue(Text(verbatim: card.next ?? ""))
            }
        }
    }
}

/// La progression des séries, en violet uni.
struct WorkoutSetsBar: View {
    let fraction: Double
    var track: Color = Color.white.opacity(0.16)

    var body: some View {
        GeometryReader { geometry in
            ZStack(alignment: .leading) {
                Capsule().fill(track)
                Capsule()
                    .fill(LivePalette.violet)
                    .frame(width: max(5, geometry.size.width * min(max(fraction, 0), 1)))
                    .widgetAccentable()
            }
        }
        .frame(height: 5)
        .accessibilityHidden(true)
    }
}

/// Teintes fixes de la Live Activity : fond sombre lavande (jamais noir pur), texte blanc.
enum LivePalette {
    static let background = Color(red: 0x1C / 255, green: 0x1C / 255, blue: 0x2B / 255)
    static let violet = Color(red: 0x9A / 255, green: 0x80 / 255, blue: 0xFF / 255)
    /// Le violet de la marque : un texte blanc s'y lit.
    static let violetFill = Color(red: 0x7C / 255, green: 0x5C / 255, blue: 0xFC / 255)
    static let coral = Color(red: 0xFF / 255, green: 0x8A / 255, blue: 0x7E / 255)
    static let success = Color(red: 0x3F / 255, green: 0xD1 / 255, blue: 0x9E / 255)
    static let secondary = Color(red: 0xAD / 255, green: 0xAB / 255, blue: 0xC3 / 255)
}

/// Les boutons de la séance (exécutés dans l'app par `LiveActivityIntent`, sans déverrouiller) :
/// pendant le repos « +30 s » et « Passer » ; sinon les répétitions en − / + et « Série faite ».
struct WorkoutActivityButtons: View {
    let card: LiveSessionCard
    var date: Date = .now
    /// Le fond et l'encre des boutons discrets : clairs sur la Live Activity, à la teinte du widget sur l'accueil.
    var neutral: Color = Color.white.opacity(0.14)
    var ink: Color = .white

    var body: some View {
        HStack(spacing: 8) {
            if card.isPaused {
                Button(intent: SurfaceTogglePauseIntent()) {
                    WideLabel(titleKey: "surfaces.activity.resume", symbol: "play.fill", fill: LivePalette.violetFill, ink: .white)
                }
            } else if card.isResting(at: date) {
                Button(intent: SurfaceAddRestIntent()) {
                    WideLabel(titleKey: "surfaces.activity.addRest", symbol: "plus", fill: neutral, ink: ink)
                }
                Button(intent: SurfaceSkipRestIntent()) {
                    WideLabel(titleKey: "surfaces.activity.skipRest", symbol: "forward.end.fill", fill: LivePalette.violetFill, ink: .white)
                }
            } else {
                if let reps = card.reps {
                    RepsStepper(reps: reps, neutral: neutral, ink: ink)
                    Button(intent: SurfaceCompleteSetIntent()) {
                        WideLabel(titleKey: "surfaces.activity.completeSet", symbol: "checkmark", fill: LivePalette.success, ink: LivePalette.background)
                    }
                }
                Button(intent: SurfaceTogglePauseIntent()) {
                    Image(systemName: "pause.fill")
                        .foregroundStyle(ink)
                        .frame(width: 36, height: 34)
                        .background(neutral, in: Capsule())
                }
                .accessibilityLabel(Text("surfaces.activity.pause"))
            }
        }
        .font(.caption.weight(.heavy))
        .buttonStyle(.plain)
    }
}

/// « − 8 reps + ».
private struct RepsStepper: View {
    let reps: Int
    let neutral: Color
    let ink: Color

    var body: some View {
        HStack(spacing: 0) {
            Button(intent: SurfaceAdjustRepsIntent(more: false)) {
                Image(systemName: "minus").frame(width: 34, height: 34).contentShape(Rectangle())
            }
            .accessibilityLabel(Text("surfaces.activity.reps.less"))
            Text("surfaces.activity.reps \(reps)")
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .frame(minWidth: 44)
            Button(intent: SurfaceAdjustRepsIntent(more: true)) {
                Image(systemName: "plus").frame(width: 34, height: 34).contentShape(Rectangle())
            }
            .accessibilityLabel(Text("surfaces.activity.reps.more"))
        }
        .foregroundStyle(ink)
        .background(neutral, in: Capsule())
    }
}

/// Un bouton plein, large, de la séance.
struct WideLabel: View {
    let titleKey: LocalizedStringKey
    let symbol: String
    let fill: Color
    let ink: Color

    var body: some View {
        Label(titleKey, systemImage: symbol)
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            .foregroundStyle(ink)
            .frame(maxWidth: .infinity, minHeight: 34)
            .background(fill, in: Capsule())
            .contentShape(Capsule())
    }
}
