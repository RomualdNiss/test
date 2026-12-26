import SwiftUI
import FadioFeatures

/// La séance complète d'une publication (lecture seule).
struct SocialSharedWorkoutView: View {
    let postID: String
    @Environment(\.fadioContext) private var context

    var body: some View {
        SocialSharedWorkoutContent(model: SharedWorkoutDetailModel(postID: postID, context: context))
    }
}

private struct SocialSharedWorkoutContent: View {
    @State private var model: SharedWorkoutDetailModel

    init(model: SharedWorkoutDetailModel) {
        _model = State(wrappedValue: model)
    }

    var body: some View {
        YouLoadableContent(state: model.state, isEmpty: { $0.exercises.isEmpty }, retry: { await model.load() }) {
            FadioEmptyState(pose: .lift, title: "social.workout.empty.title", message: "social.workout.empty.message")
        } content: { detail, stale in
            ScrollView {
                VStack(alignment: .leading, spacing: FadioSpacing.m) {
                    if stale { YouStaleNote() }
                    if let duration = detail.durationSec, duration > 0 {
                        Label {
                            Text(verbatim: SocialFormat.duration(duration))
                        } icon: {
                            Image(systemName: "clock.fill")
                        }
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.fadioInk2)
                        .accessibilityLabel(Text("social.stat.duration") + Text(verbatim: ", \(SocialFormat.duration(duration))"))
                    }
                    ForEach(DoneWorkout.blocks(DoneWorkout.exercises(of: detail))) { block in
                        DoneBlockCard(block: block)
                    }
                }
                .padding(.horizontal)
                .padding(.vertical, FadioSpacing.m)
            }
            .background(.fadioBackground)
        }
        .navigationTitle(Text(verbatim: model.state.value?.name ?? ""))
        .navigationBarTitleDisplayMode(.inline)
        .task { await model.load() }
    }
}
