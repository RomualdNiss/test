import SwiftUI
import FadioFeatures

/// « Publier » : quelques mots, une séance si on veut, et qui la voit.
struct SocialNewPostView: View {
    @Environment(\.fadioContext) private var context

    var body: some View {
        SocialNewPostContent(model: NewPostModel(context: context))
    }
}

private struct SocialNewPostContent: View {
    @State private var model: NewPostModel
    @FocusState private var focused: Bool
    @Environment(\.fadioContext) private var context
    @Environment(AppModel.self) private var app
    @Environment(AppRouter.self) private var router

    init(model: NewPostModel) {
        _model = State(wrappedValue: model)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: FadioSpacing.m) {
                writer
                VStack(alignment: .leading, spacing: FadioSpacing.xs) {
                    SocialPeopleTitle(title: Text("social.post.attach"))
                    attachment
                }
                VStack(alignment: .leading, spacing: FadioSpacing.xs) {
                    SocialPeopleTitle(title: Text("you.share.visibility"))
                    Picker("you.share.visibility", selection: $model.visibility) {
                        Text("social.privacy.public").tag(SocialVisibility.public)
                        Text("social.privacy.friends").tag(SocialVisibility.friends)
                    }
                    .pickerStyle(.segmented)
                }
                Button("social.post.publish") { publish() }
                    .buttonStyle(.fadioPrimary)
                    .disabled(!model.canPublish)
            }
            .padding(FadioSpacing.m)
        }
        .scrollDismissesKeyboard(.interactively)
        .background(.fadioBackground)
        .navigationTitle("social.post.title")
        .navigationBarTitleDisplayMode(.inline)
        // Un geste maladroit ne doit pas effacer un texte commencé : « Annuler » reste là.
        .interactiveDismissDisabled(!model.trimmedText.isEmpty)
        .task { await model.load() }
        .onAppear { focused = true }
        .youWriteErrorAlert($model.writeError)
    }

    private var writer: some View {
        FadioCard {
            HStack(spacing: FadioSpacing.s) {
                YouAvatar(person: app.youMe, size: 40)
                YouPersonName(person: app.youMe)
                    .font(.headline)
                    .foregroundStyle(.fadioInk)
            }
            .accessibilityElement(children: .combine)
            TextField("social.post.placeholder", text: $model.text, axis: .vertical)
                .lineLimit(4...12)
                .foregroundStyle(.fadioInk)
                .focused($focused)
                .accessibilityIdentifier("social.post.text")
            if model.trimmedText.count > model.limit - 100 {
                Text("you.share.note.count \(model.trimmedText.count) \(model.limit)")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(model.trimmedText.count > model.limit ? Color.fadioCoralText : Color.fadioInk3)
            }
        }
    }

    @ViewBuilder
    private var attachment: some View {
        let sessions = model.recentSessions.value ?? []
        FadioCard(padding: FadioSpacing.s) {
            if let session = model.session {
                HStack(spacing: FadioSpacing.s) {
                    FadioIconBadge(systemName: "dumbbell.fill", color: .fadioViolet, size: 40)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(verbatim: name(session))
                            .font(.body.weight(.semibold))
                            .foregroundStyle(.fadioInk)
                        if let day = day(session) {
                            Text(verbatim: day)
                                .font(.subheadline)
                                .foregroundStyle(.fadioInk2)
                        }
                    }
                    .accessibilityElement(children: .combine)
                    Spacer(minLength: 0)
                    Button {
                        model.session = nil
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(.fadioInk3)
                            .frame(width: 44, height: 44)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(Text("social.post.workout.remove"))
                }
            } else {
                Menu {
                    ForEach(sessions) { session in
                        Button {
                            model.session = session
                        } label: {
                            Text(verbatim: name(session))
                            if let day = day(session) { Text(verbatim: day) }
                        }
                    }
                } label: {
                    HStack(spacing: FadioSpacing.s) {
                        FadioIconBadge(systemName: "dumbbell.fill", color: .fadioViolet, size: 40)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("social.post.workout")
                                .font(.body.weight(.semibold))
                                .foregroundStyle(.fadioInk)
                            Text(attachHint(sessions))
                                .font(.subheadline)
                                .foregroundStyle(.fadioInk2)
                                .multilineTextAlignment(.leading)
                        }
                        Spacer(minLength: 0)
                        Image(systemName: "chevron.up.chevron.down")
                            .font(.footnote.weight(.bold))
                            .foregroundStyle(.fadioInk3)
                            .accessibilityHidden(true)
                    }
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(sessions.isEmpty)
            }
        }
    }

    private func attachHint(_ sessions: [WorkoutSession]) -> LocalizedStringKey {
        if model.recentSessions.isLoading, sessions.isEmpty { return "state.loading" }
        return sessions.isEmpty ? "social.post.workout.none" : "social.post.workout.hint"
    }

    private func name(_ session: WorkoutSession) -> String {
        guard let name = session.name, !name.isEmpty else { return String(localized: "you.workout.untitled") }
        return name
    }

    private func day(_ session: WorkoutSession) -> String? {
        guard let text = session.entryDate, let day = DayKey(String(text.prefix(10))) else { return nil }
        var style = Date.FormatStyle.dateTime.weekday(.wide).day().month(.wide)
        style.timeZone = context.timeZone()
        return context.startOfDay(day).formatted(style)
    }

    private func publish() {
        focused = false
        Task {
            await model.publish(label: YouSyncLabel.post)
            guard model.isPublished else { return }
            Haptics.success()
            router.dismissSheet()
        }
    }
}
