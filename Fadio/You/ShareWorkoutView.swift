import SwiftUI
import FadioFeatures

/// Partager une séance terminée : en image (story ou carré, logo FADIO en haut à gauche, feuille de partage d'iOS)
/// et dans le fil FADIO (un mot, qui peut la voir, puis « Partager »).
struct YouShareWorkoutView: View {
    let sessionID: String
    @Environment(\.fadioContext) private var context

    var body: some View {
        ShareWorkoutContent(model: ShareWorkoutModel(sessionID: sessionID, context: context,
                                                     preferences: ShareImagePreferences(store: SurfacesMemory.shared)))
    }
}

private struct ShareWorkoutContent: View {
    @State private var model: ShareWorkoutModel
    @Environment(AppRouter.self) private var router
    @Environment(AppModel.self) private var app

    init(model: ShareWorkoutModel) {
        _model = State(wrappedValue: model)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: FadioSpacing.l) {
                ShareImageComposer(content: model.card, format: $model.format, style: $model.style,
                                   username: app.profile?.username)
                    .fadioSkeleton(isLoading)

                FadioSectionHeader("surfaces.share.feed.section")
                FadioCard {
                    summary
                    Divider().overlay(Color.fadioLine)
                    noteField
                    Divider().overlay(Color.fadioLine)
                    visibilityRow
                }
                Text("you.share.footer")
                    .font(.footnote)
                    .foregroundStyle(.fadioInk2)
                Button {
                    shareInFeed()
                } label: {
                    Label(model.isShared ? LocalizedStringKey("surfaces.share.feed.done") : LocalizedStringKey("you.share.action"),
                          systemImage: feedSymbol)
                }
                .buttonStyle(.fadioSecondaryWide)
                .disabled(!canShareInFeed)
            }
            .padding(FadioSpacing.m)
        }
        .scrollDismissesKeyboard(.interactively)
        .background(Color.fadioBackground)
        .navigationTitle("you.share.title")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("you.share.action") { shareInFeed() }
                    .disabled(!canShareInFeed)
            }
        }
        .task { await model.load() }
        .youWriteErrorAlert($model.writeError)
    }

    private var isLoading: Bool {
        switch model.session {
        case .idle, .loading(.none): return true
        default: return false
        }
    }

    private var feedSymbol: String { model.isShared ? "checkmark.circle.fill" : "person.2.fill" }

    private var canShareInFeed: Bool {
        !model.isShared && model.note.count <= ShareWorkoutModel.noteLimit
    }

    private func shareInFeed() {
        Task {
            await model.share(label: YouSyncLabel.share)
            if model.isShared {
                Haptics.success()
                router.dismissSheet()
            }
        }
    }

    /// Le résumé de la séance (ce que le fil montrera).
    @ViewBuilder
    private var summary: some View {
        HStack(spacing: FadioSpacing.s) {
            FadioIconBadge(systemName: "dumbbell.fill", color: .fadioCoral, size: 36)
            switch model.session {
            case .idle, .loading(.none):
                Text("state.loading")
                    .foregroundStyle(.fadioInk2)
            case .failed(_, .none):
                // La séance reste partageable sans son résumé (hors ligne).
                Text("you.share.noSummary")
                    .foregroundStyle(.fadioInk2)
            default:
                if let session = model.session.value ?? nil {
                    VStack(alignment: .leading, spacing: 2) {
                        if let name = session.name {
                            Text(verbatim: name).font(.headline).foregroundStyle(.fadioInk)
                        } else {
                            Text("you.workout.untitled").font(.headline).foregroundStyle(.fadioInk)
                        }
                        HStack(spacing: FadioSpacing.xs) {
                            if let duration = session.durationSec {
                                Text(Duration.seconds(duration), format: .units(allowed: [.hours, .minutes], width: .wide))
                            }
                            if let count = session.exerciseCount {
                                Text("you.share.exercises \(count)")
                            }
                        }
                        .font(.subheadline)
                        .foregroundStyle(.fadioInk2)
                    }
                } else {
                    Text("you.share.noSummary")
                        .foregroundStyle(.fadioInk2)
                }
            }
            Spacer(minLength: 0)
        }
        .accessibilityElement(children: .combine)
    }

    private var noteField: some View {
        VStack(alignment: .leading, spacing: FadioSpacing.xxs) {
            Text("you.share.note")
                .font(.subheadline.weight(.bold))
                .foregroundStyle(.fadioInk)
            TextField("you.share.note.placeholder", text: $model.note, axis: .vertical)
                .lineLimit(3...8)
                .frame(minHeight: 44, alignment: .topLeading)
            Text("you.share.note.count \(model.note.count) \(ShareWorkoutModel.noteLimit)")
                .font(.caption.monospacedDigit())
                .foregroundStyle(model.note.count > ShareWorkoutModel.noteLimit ? Color.fadioCoralText : Color.fadioInk3)
        }
    }

    private var visibilityRow: some View {
        ViewThatFits(in: .horizontal) {
            HStack {
                Text("you.share.visibility")
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(.fadioInk)
                Spacer(minLength: FadioSpacing.xs)
                visibilityPicker
            }
            VStack(alignment: .leading, spacing: FadioSpacing.xxs) {
                Text("you.share.visibility")
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(.fadioInk)
                visibilityPicker
            }
        }
        .frame(minHeight: 44)
    }

    private var visibilityPicker: some View {
        Picker("you.share.visibility", selection: $model.visibility) {
            Text("you.visibility.friends").tag(SocialVisibility.friends)
            Text("you.visibility.public").tag(SocialVisibility.public)
            Text("you.visibility.private").tag(SocialVisibility.private)
        }
        .pickerStyle(.menu)
        .tint(Color.fadioVioletText)
    }
}
