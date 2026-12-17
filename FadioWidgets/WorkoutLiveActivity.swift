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
                .activityBackgroundTint(WidgetPalette.surface)
                .activitySystemActionForegroundColor(WidgetPalette.accent)
                .widgetURL(DeepLink.resumeWorkout.url)
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Label {
                        Text(verbatim: context.attributes.sessionName)
                            .lineLimit(1)
                    } icon: {
                        Image(systemName: "dumbbell.fill")
                            .foregroundStyle(WidgetPalette.accent)
                    }
                    .font(.caption.weight(.semibold))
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
                    .foregroundStyle(WidgetPalette.accent)
                    .accessibilityLabel(Text(verbatim: context.attributes.sessionName))
            } compactTrailing: {
                RestOrClock(attributes: context.attributes, state: context.shownState)
                    .font(.caption2.monospacedDigit())
                    .frame(maxWidth: 52)
            } minimal: {
                Image(systemName: Self.minimalSymbolName(context.shownState))
                    .foregroundStyle(WidgetPalette.accent)
            }
            .widgetURL(DeepLink.resumeWorkout.url)
            .keylineTint(WidgetPalette.accent)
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
                .foregroundStyle(WidgetPalette.sky)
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

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Label {
                    Text(verbatim: attributes.sessionName)
                        .lineLimit(1)
                } icon: {
                    Image(systemName: "dumbbell.fill")
                        .foregroundStyle(WidgetPalette.accent)
                }
                .font(.subheadline.weight(.semibold))
                Spacer()
                WorkoutClock(attributes: attributes, state: state)
                    .font(.subheadline.monospacedDigit())
                    .multilineTextAlignment(.trailing)
                    .frame(maxWidth: 90, alignment: .trailing)
            }
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: state.title)
                        .font(.headline)
                        .lineLimit(1)
                    Text(verbatim: state.detail)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer()
                if let end = state.restEndsAt, end > Date(), !state.isPaused {
                    VStack(alignment: .trailing, spacing: 0) {
                        Text("surfaces.activity.rest")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                        Text(timerInterval: Date()...end, countsDown: true)
                            .font(.title3.monospacedDigit().weight(.semibold))
                            .foregroundStyle(WidgetPalette.sky)
                            .multilineTextAlignment(.trailing)
                            .frame(maxWidth: 80, alignment: .trailing)
                    }
                    .accessibilityElement(children: .combine)
                }
            }
            if state.totalSets > 0 {
                ProgressView(value: Double(min(state.completedSets, state.totalSets)), total: Double(state.totalSets)) {
                    Text("surfaces.activity.sets \(state.completedSets) \(state.totalSets)")
                        .font(.caption2)
                }
                .tint(WidgetPalette.accent)
            }
            WorkoutActivityButtons(state: state)
        }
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
                .tint(WidgetPalette.success)
            }
            Button(intent: SurfaceTogglePauseIntent()) {
                if state.isPaused {
                    Label("surfaces.activity.resume", systemImage: "play.fill")
                } else {
                    Label("surfaces.activity.pause", systemImage: "pause.fill")
                }
            }
        }
        .font(.caption.weight(.semibold))
        .buttonStyle(.bordered)
        .tint(WidgetPalette.accent)
    }
}
