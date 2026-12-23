import SwiftUI
import FadioFeatures

/// L'anneau du repos : plein au départ, il se vide jusqu'à la série suivante. Orange sur les cinq dernières secondes.
struct RestRing: View {
    let rest: RestTimer
    var diameter: CGFloat = 88
    var lineWidth: CGFloat = 8
    var fontSize: CGFloat = 23
    var caption: LocalizedStringKey?

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    static let ending = Color(red: 1, green: 0x9F / 255, blue: 0x2E / 255)

    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.25)) { context in
            let left = rest.remaining(at: context.date)
            let isEnding = left <= 5
            // Un battement par seconde.
            let beats = isEnding && !reduceMotion && left.truncatingRemainder(dividingBy: 1) > 0.6
            ZStack {
                Circle().stroke(Color.fadioTrack, lineWidth: lineWidth)
                Circle()
                    .trim(from: 0, to: rest.fraction(at: context.date))
                    .stroke(isEnding ? Self.ending : Color.fadioViolet, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .animation(reduceMotion ? nil : .linear(duration: 0.25), value: context.date)
                VStack(spacing: 0) {
                    Text(verbatim: WorkoutText.clock(left.rounded(.up)))
                        .font(.system(size: fontSize, weight: .heavy, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(Color.fadioInk)
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                    if let caption {
                        Text(caption)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(Color.fadioInk2)
                    }
                }
                .padding(.horizontal, lineWidth + 4)
            }
            .padding(lineWidth / 2)
            .frame(width: diameter, height: diameter)
            .scaleEffect(beats ? 1.05 : 1)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.2), value: beats)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text("workout.rest.remaining"))
            .accessibilityValue(Text(verbatim: WorkoutText.clock(left.rounded(.up))))
        }
    }
}

/// Le repos, posé en bas de l'écran : l'anneau, ce qui vient, −15, +15 et Passer. À zéro, un « Go » vert pendant trois secondes.
struct RestDock: View {
    let engine: LiveWorkoutModel
    let expand: () -> Void
    @Binding var go: Date?

    var body: some View {
        if let rest = engine.state?.rest {
            card {
                Button(action: expand) { RestRing(rest: rest) }
                    .buttonStyle(.plain)
                    .accessibilityHint(Text("workout.rest.expand"))
                    .accessibilityIdentifier("workout.rest.ring")
                VStack(alignment: .leading, spacing: FadioSpacing.xs) {
                    nextLine { String(localized: "workout.rest.then \($0)") }
                    HStack(spacing: FadioSpacing.xs) {
                        Button { engine.addRest(-15) } label: { Text(verbatim: "−15") }
                            .buttonStyle(LiveQuietStyle())
                            .accessibilityLabel(Text("workout.rest.less"))
                        Button { engine.addRest(15) } label: { Text(verbatim: "+15") }
                            .buttonStyle(LiveQuietStyle())
                            .accessibilityLabel(Text("workout.rest.more"))
                        Button { engine.skipRest() } label: { Text("workout.rest.skip") }
                            .buttonStyle(RestSkipStyle())
                            .accessibilityIdentifier("workout.rest.skip")
                    }
                }
            }
        } else if go != nil {
            card {
                ZStack {
                    Circle().stroke(Color.fadioSuccess, lineWidth: 8).padding(4)
                    Text("workout.rest.go")
                        .font(.system(size: 23, weight: .heavy, design: .rounded))
                        .foregroundStyle(Color.fadioSuccessText)
                }
                .frame(width: 88, height: 88)
                nextLine { String(localized: "workout.rest.back \($0)") }
            }
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("workout.rest.go")
        }
    }

    private func card<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        HStack(spacing: FadioSpacing.m) { content() }
            .padding(FadioSpacing.s)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.fadioSurface, in: RoundedRectangle(cornerRadius: 30, style: .continuous))
            .overlay { RoundedRectangle(cornerRadius: 30, style: .continuous).strokeBorder(Color.fadioLine, lineWidth: 1) }
            .shadow(color: .black.opacity(0.18), radius: 18, y: 8)
            .padding(.horizontal, FadioSpacing.s)
            .padding(.bottom, FadioSpacing.xs)
            .transition(.move(edge: .bottom).combined(with: .opacity))
    }

    /// Le nom de l'exercice suivant, puis « Ensuite, 22 kg × 10 ».
    private func nextLine(_ sentence: (String) -> String) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            if let current = engine.current {
                Text(verbatim: current.exercise.name)
                    .font(.headline.weight(.heavy))
                    .foregroundStyle(Color.fadioInk)
                    .lineLimit(1)
                Text(verbatim: sentence(WorkoutText.plan(current.exercise, current.set)))
                    .font(.subheadline.monospacedDigit())
                    .foregroundStyle(Color.fadioInk2)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

/// « Passer », en violet et un peu plus large que ses voisins.
private struct RestSkipStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.subheadline.weight(.heavy))
            .foregroundStyle(.white)
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .padding(.horizontal, FadioSpacing.s)
            .frame(minWidth: 84, maxWidth: .infinity, minHeight: 44)
            .background(Color.fadioVioletFill.opacity(configuration.isPressed ? 0.8 : 1), in: Capsule())
            .contentShape(Capsule())
    }
}

/// Le repos en grand, ouvert en touchant l'anneau.
struct RestBigView: View {
    let engine: LiveWorkoutModel
    let rest: RestTimer
    let collapse: () -> Void

    var body: some View {
        ScrollView {
            VStack(spacing: FadioSpacing.l) {
                RestRing(rest: rest, diameter: 248, lineWidth: 16, fontSize: 66, caption: "workout.rest.of \(WorkoutText.clock(rest.total))")
                    .padding(.top, FadioSpacing.m)
                HStack(spacing: FadioSpacing.xs) {
                    Button { engine.addRest(-15) } label: { Text("workout.rest.minus15") }
                        .buttonStyle(LiveQuietStyle(minHeight: 50))
                        .accessibilityLabel(Text("workout.rest.less"))
                    Button { engine.addRest(15) } label: { Text("workout.rest.plus15") }
                        .buttonStyle(LiveQuietStyle(minHeight: 50))
                        .accessibilityLabel(Text("workout.rest.more"))
                    Button { engine.restartRest() } label: { Text("workout.rest.restart") }
                        .buttonStyle(LiveQuietStyle(minHeight: 50))
                }
                Button { engine.skipRest() } label: { Text("workout.rest.skip") }
                    .buttonStyle(.fadioPrimary)
                    .accessibilityIdentifier("workout.rest.skip")
                if let current = engine.current, let state = engine.state {
                    LiveCard {
                        HStack(spacing: FadioSpacing.s) {
                            LiveExerciseThumb(exercise: current.exercise, size: 44)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(verbatim: current.exercise.name)
                                    .font(.headline.weight(.heavy))
                                Text(verbatim: String(localized: "workout.rest.next \(WorkoutText.place(of: current.exercise, setIndex: current.setNumber - 1, in: state))"))
                                    .font(.subheadline)
                                    .foregroundStyle(Color.fadioInk2)
                            }
                            Spacer(minLength: 0)
                            Text(verbatim: WorkoutText.plan(current.exercise, current.set))
                                .font(.headline.weight(.heavy).monospacedDigit())
                                .lineLimit(1)
                                .minimumScaleFactor(0.7)
                        }
                    }
                    .accessibilityElement(children: .combine)
                }
                Button("workout.rest.collapse", action: collapse)
                    .buttonStyle(LiveLinkStyle())
                    .accessibilityIdentifier("workout.rest.collapse")
            }
            .padding(.horizontal, FadioSpacing.m)
            .padding(.bottom, FadioSpacing.xl)
        }
    }
}
