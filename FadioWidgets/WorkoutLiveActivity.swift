import ActivityKit
import AppIntents
import SwiftUI
import WidgetKit
import FadioFeatures

/// La séance en direct sur l'écran verrouillé et dans la Dynamic Island.
/// L'app (agent Séance) démarre, met à jour et termine l'activité ; les boutons passent par `WorkoutActivityBridge`.
struct WorkoutLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: WorkoutActivityAttributes.self) { context in
            WorkoutLockScreenView(attributes: context.attributes, state: context.shownState)
                .padding()
                .activityBackgroundTint(LivePalette.background)
                .activitySystemActionForegroundColor(Color.white)
                .widgetURL(DeepLink.resumeWorkout.url)
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Label {
                        Text(verbatim: context.attributes.sessionName)
                            .lineLimit(1)
                    } icon: {
                        Image(systemName: "dumbbell.fill")
                            .foregroundStyle(LivePalette.violet)
                    }
                    .font(.caption.weight(.heavy))
                }
                DynamicIslandExpandedRegion(.trailing) {
                    WorkoutClock(attributes: context.attributes, state: context.shownState)
                        .font(.caption.monospacedDigit())
                }
                DynamicIslandExpandedRegion(.center) {
                    VStack(spacing: 2) {
                        Text(verbatim: context.state.title)
                            .font(.headline)
                            .lineLimit(1)
                        Text(verbatim: context.state.detail)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
                DynamicIslandExpandedRegion(.bottom) {
                    WorkoutActivityButtons(state: context.shownState)
                }
            } compactLeading: {
                Image(systemName: "dumbbell.fill")
                    .foregroundStyle(LivePalette.violet)
                    .accessibilityLabel(Text(verbatim: context.attributes.sessionName))
            } compactTrailing: {
                RestOrClock(attributes: context.attributes, state: context.shownState)
                    .font(.caption2.monospacedDigit())
                    .frame(maxWidth: 52)
            } minimal: {
                Image(systemName: Self.minimalSymbolName(context.shownState))
                    .foregroundStyle(LivePalette.violet)
            }
            .widgetURL(DeepLink.resumeWorkout.url)
            .keylineTint(LivePalette.violet)
        }
    }
}

extension ActivityViewContext where Attributes == WorkoutActivityAttributes {
    /// L'état à dessiner : l'activité est périmée à la fin du repos (`staleDate`), le repos est alors fini
    /// même si l'app, suspendue, n'a pas encore envoyé de mise à jour.
    var shownState: WorkoutActivityAttributes.ContentState {
        guard isStale else { return state }
        var shown = state
        shown.restEndsAt = nil
        return shown
    }
}

extension WorkoutLiveActivity {
    /// Symbole de la Dynamic Island minimale : minuteur pendant le repos.
    static func minimalSymbolName(_ state: WorkoutActivityAttributes.ContentState) -> String {
        (state.restEndsAt ?? .distantPast) > Date() && !state.isPaused ? "timer" : "dumbbell.fill"
    }
}

/// Repos en cours, sinon le chrono de la séance.
struct RestOrClock: View {
    let attributes: WorkoutActivityAttributes
    let state: WorkoutActivityAttributes.ContentState

    var body: some View {
        if let end = state.restEndsAt, end > Date(), !state.isPaused {
            Text(timerInterval: Date()...end, countsDown: true)
                .foregroundStyle(LivePalette.coral)
                .multilineTextAlignment(.trailing)
        } else {
            WorkoutClock(attributes: attributes, state: state)
                .multilineTextAlignment(.trailing)
        }
    }
}

/// Le chrono de la séance (ou « En pause »).
struct WorkoutClock: View {
    let attributes: WorkoutActivityAttributes
    let state: WorkoutActivityAttributes.ContentState

    var body: some View {
        if state.isPaused {
            Text("surfaces.activity.paused")
        } else {
            Text(attributes.startedAt, style: .timer)
        }
    }
}

struct WorkoutLockScreenView: View {
    let attributes: WorkoutActivityAttributes
    let state: WorkoutActivityAttributes.ContentState
    @Environment(\.widgetRenderingMode) private var renderingMode

    private var restEnd: Date? {
        guard let end = state.restEndsAt, end > Date(), !state.isPaused else { return nil }
        return end
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Label {
                    Text(verbatim: attributes.sessionName)
                        .lineLimit(1)
                } icon: {
                    Image(systemName: "dumbbell.fill")
                        .foregroundStyle(LivePalette.violet)
                }
                .font(.subheadline.weight(.heavy))
                .foregroundStyle(Color.white)
                Spacer()
                WorkoutClock(attributes: attributes, state: state)
                    .font(.subheadline.weight(.bold).monospacedDigit())
                    .foregroundStyle(LivePalette.secondary)
                    .multilineTextAlignment(.trailing)
                    .frame(maxWidth: 90, alignment: .trailing)
            }
            HStack(alignment: .center, spacing: 10) {
                if renderingMode == .fullColor {
                    Image("widget-mascot-lift")
                        .resizable()
                        .scaledToFit()
                        .frame(width: 44, height: 44)
                        .accessibilityHidden(true)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: state.title)
                        .font(.headline.weight(.heavy))
                        .foregroundStyle(Color.white)
                        .lineLimit(1)
                    Text(verbatim: state.detail)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(LivePalette.secondary)
                        .lineLimit(1)
                }
                Spacer()
                if let end = restEnd {
                    VStack(alignment: .trailing, spacing: 0) {
                        Text("surfaces.activity.rest")
                            .font(.caption2.weight(.heavy))
                            .textCase(.uppercase)
                            .foregroundStyle(LivePalette.secondary)
                        Text(timerInterval: Date()...end, countsDown: true)
                            .font(.title2.monospacedDigit().weight(.black))
                            .foregroundStyle(LivePalette.coral)
                            .multilineTextAlignment(.trailing)
                            .frame(maxWidth: 90, alignment: .trailing)
                    }
                    .accessibilityElement(children: .combine)
                }
            }
            if state.totalSets > 0 {
                VStack(alignment: .leading, spacing: 4) {
                    WorkoutSetsBar(completed: state.completedSets, total: state.totalSets)
                    Text("surfaces.activity.sets \(state.completedSets) \(state.totalSets)")
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(LivePalette.secondary)
                }
                .accessibilityElement(children: .combine)
            }
            WorkoutActivityButtons(state: state)
        }
    }
}

/// La progression des séries, au dégradé de la marque (le mode séance est l'un de ses trois usages).
struct WorkoutSetsBar: View {
    let completed: Int
    let total: Int

    var body: some View {
        GeometryReader { geometry in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.white.opacity(0.16))
                Capsule()
                    .fill(LivePalette.gradient)
                    .frame(width: max(6, geometry.size.width * fraction))
                    .widgetAccentable()
            }
        }
        .frame(height: 6)
        .accessibilityHidden(true)
    }

    private var fraction: Double {
        guard total > 0 else { return 0 }
        return min(max(Double(completed) / Double(total), 0), 1)
    }
}

/// Teintes fixes de la Live Activity : fond sombre lavande (jamais noir pur), texte blanc.
enum LivePalette {
    static let background = Color(red: 0x1C / 255, green: 0x1C / 255, blue: 0x2B / 255)
    static let violet = Color(red: 0x9A / 255, green: 0x80 / 255, blue: 0xFF / 255)
    static let coral = Color(red: 0xFF / 255, green: 0x8A / 255, blue: 0x7E / 255)
    static let success = Color(red: 0x3F / 255, green: 0xD1 / 255, blue: 0x9E / 255)
    static let secondary = Color(red: 0xAD / 255, green: 0xAB / 255, blue: 0xC3 / 255)
    static var gradient: LinearGradient {
        LinearGradient(colors: [Color(red: 0x7C / 255, green: 0x5C / 255, blue: 0xFC / 255), coral],
                       startPoint: .leading, endPoint: .trailing)
    }
}

/// Les boutons de la séance (exécutés dans l'app par `LiveActivityIntent`).
struct WorkoutActivityButtons: View {
    let state: WorkoutActivityAttributes.ContentState

    private var isResting: Bool {
        guard let end = state.restEndsAt else { return false }
        return end > Date()
    }

    var body: some View {
        HStack(spacing: 8) {
            if isResting && !state.isPaused {
                Button(intent: SurfaceAddRestIntent()) {
                    Label("surfaces.activity.addRest", systemImage: "plus")
                }
                Button(intent: SurfaceSkipRestIntent()) {
                    Label("surfaces.activity.skipRest", systemImage: "forward.end.fill")
                }
            } else if !state.isPaused {
                Button(intent: SurfaceCompleteSetIntent()) {
                    Label("surfaces.activity.completeSet", systemImage: "checkmark")
                }
                .tint(LivePalette.success)
            }
            Button(intent: SurfaceTogglePauseIntent()) {
                if state.isPaused {
                    Label("surfaces.activity.resume", systemImage: "play.fill")
                } else {
                    Label("surfaces.activity.pause", systemImage: "pause.fill")
                }
            }
        }
        .font(.caption.weight(.heavy))
        .buttonStyle(.bordered)
        .tint(LivePalette.violet)
    }
}
