import SwiftUI
import FadioFeatures

/// Partager une séance terminée : un mot, qui peut la voir, puis « Partager ».
struct YouShareWorkoutView: View {
    let sessionID: String
    @Environment(\.fadioContext) private var context

    var body: some View {
        ShareWorkoutContent(model: ShareWorkoutModel(sessionID: sessionID, context: context))
    }
}

private struct ShareWorkoutContent: View {
    @State private var model: ShareWorkoutModel
    @Environment(AppRouter.self) private var router

    init(model: ShareWorkoutModel) {
        _model = State(wrappedValue: model)
    }

    var body: some View {
        Form {
            Section {
                switch model.session {
                case .idle, .loading(.none):
                    ProgressView().accessibilityLabel(Text("state.loading"))
                case .failed(_, .none):
                    // La séance reste partageable sans son résumé (hors ligne).
                    Label("you.share.noSummary", systemImage: "dumbbell")
                default:
                    if let session = model.session.value ?? nil {
                        VStack(alignment: .leading, spacing: 4) {
                            if let name = session.name {
                                Text(verbatim: name).font(.headline)
                            } else {
                                Text("you.workout.untitled").font(.headline)
                            }
                            if let duration = session.durationSec {
                                Text(Duration.seconds(duration), format: .units(allowed: [.hours, .minutes], width: .wide))
                                    .foregroundStyle(.secondary)
                            }
                            if let count = session.exerciseCount {
                                Text("you.share.exercises \(count)")
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .accessibilityElement(children: .combine)
                    } else {
                        Label("you.share.noSummary", systemImage: "dumbbell")
                    }
                }
            }
            Section {
                TextField("you.share.note.placeholder", text: $model.note, axis: .vertical)
                    .lineLimit(3...8)
                Text("you.share.note.count \(model.note.count) \(ShareWorkoutModel.noteLimit)")
                    .font(.caption)
                    .foregroundStyle(model.note.count > ShareWorkoutModel.noteLimit ? Color("Coral") : .secondary)
            } header: {
                Text("you.share.note")
            }
            Section {
                Picker("you.share.visibility", selection: $model.visibility) {
                    Text("you.visibility.friends").tag(SocialVisibility.friends)
                    Text("you.visibility.public").tag(SocialVisibility.public)
                    Text("you.visibility.private").tag(SocialVisibility.private)
                }
            } footer: {
                Text("you.share.footer")
            }
        }
        .navigationTitle("you.share.title")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("you.share.action") {
                    Task {
                        await model.share(label: YouSyncLabel.share)
                        if model.isShared { router.dismissSheet() }
                    }
                }
                .disabled(model.isShared || model.note.count > ShareWorkoutModel.noteLimit)
            }
        }
        .task { await model.load() }
        .youWriteErrorAlert($model.writeError)
    }
}
