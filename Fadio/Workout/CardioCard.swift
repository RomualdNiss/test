import SwiftUI
import FadioFeatures

/// Un cardio de la séance, tout sur une carte : lancer le chrono (avec ou sans objectif), ou saisir ce qui est déjà fait.
struct CardioCard: View {
    let engine: LiveWorkoutModel
    let exercise: LiveExercise
    /// Le tour à faire ; nil : tout est fait.
    let lap: LiveSet?
    var isCurrent = true

    @State private var showsDetails = false
    @State private var wheel: Wheel?

    private enum Wheel: String, Identifiable {
        case duration, goal
        var id: String { rawValue }
    }

    var body: some View {
        LiveCard(isCurrent: isCurrent && lap != nil, spacing: FadioSpacing.s) {
            header
            if let lap {
                if let timer = engine.state?.cardio, timer.setID == lap.id {
                    CardioRunning(engine: engine, timer: timer)
                } else {
                    laps
                    form(lap)
                }
            } else {
                laps
                HStack(spacing: FadioSpacing.xs) {
                    Button("workout.cardio.edit") {
                        guard let last = exercise.completedLaps.last else { return }
                        Task { await engine.uncomplete(exerciseID: exercise.id, setID: last.id) }
                    }
                    .buttonStyle(LiveQuietStyle(minHeight: 48))
                    Button("workout.cardio.addLap") {
                        engine.addSet(to: exercise.id)
                        engine.select(exerciseID: exercise.id)
                    }
                    .buttonStyle(LiveQuietStyle(minHeight: 48))
                    .accessibilityIdentifier("workout.cardio.addLap")
                }
            }
        }
        .sheet(item: $wheel) { wheel in
            if let lap {
                switch wheel {
                case .duration:
                    DurationSheet(title: "workout.cardio.duration", initial: lap.durationSec) { value in edit(lap) { $0.durationSec = value } }
                case .goal:
                    DurationSheet(title: "workout.cardio.goal", initial: lap.goalSec ?? 20 * 60, allowsNone: lap.goalSec != nil) {
                        engine.setCardioGoal($0, exerciseID: exercise.id, setID: lap.id)
                    }
                }
            }
        }
    }

    private var header: some View {
        HStack(spacing: FadioSpacing.s) {
            CardioBadge()
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: exercise.name)
                    .font(.headline.weight(.heavy))
                if lap == nil {
                    Text("workout.cardio.finished").font(.subheadline).foregroundStyle(Color.fadioInk2)
                } else {
                    Text("workout.cardio.lap \(exercise.completedSets + 1)").font(.subheadline).foregroundStyle(Color.fadioInk2)
                }
            }
            Spacer(minLength: 0)
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }

    /// Les tours faits : « 20:00, 3,2 km » et la pente.
    @ViewBuilder
    private var laps: some View {
        if !exercise.completedLaps.isEmpty {
            VStack(spacing: FadioSpacing.xs) {
                ForEach(Array(exercise.completedLaps.enumerated()), id: \.element.id) { item in
                    SwipeToDelete {
                        Task { await engine.deleteSet(exerciseID: exercise.id, setID: item.element.id) }
                    } content: {
                        HStack(spacing: FadioSpacing.s) {
                            LetterChip(letter: String(item.offset + 1))
                            Text(verbatim: WorkoutText.lap(item.element))
                                .font(.subheadline.weight(.semibold).monospacedDigit())
                            Spacer(minLength: 0)
                            if exercise.asksSlope { slope(item.element) }
                        }
                        .accessibilityElement(children: .combine)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func slope(_ set: LiveSet) -> some View {
        Group {
            if let slope = set.slopePct {
                Text(verbatim: WorkoutText.percent(slope))
            } else {
                Text("workout.cardio.flat")
            }
        }
        .font(.subheadline.monospacedDigit())
        .foregroundStyle(Color.fadioInk2)
    }

    @ViewBuilder
    private func form(_ lap: LiveSet) -> some View {
        HStack(spacing: FadioSpacing.xs) {
            LiveDurationBox(title: "workout.cardio.duration", seconds: lap.durationSec) { wheel = .duration }
                .accessibilityIdentifier("workout.cardio.duration")
            VStack(alignment: .leading, spacing: 2) {
                Text("workout.cardio.distance")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Color.fadioInk2)
                    .accessibilityHidden(true)
                LiveNumberField(label: "workout.cardio.distance", value: lap.distanceKm, placeholder: zero) { value in edit(lap) { $0.distanceKm = value } }
                    .font(.system(size: 22, weight: .heavy, design: .rounded))
                    .accessibilityIdentifier("workout.cardio.distance")
            }
            .padding(.horizontal, FadioSpacing.s)
            .frame(maxWidth: .infinity, minHeight: 62, alignment: .leading)
            .background(Color.fadioSurface2, in: RoundedRectangle(cornerRadius: FadioRadius.control, style: .continuous))
        }
        if let pace = lap.paceSecPerKm, let speed = lap.speedKmh {
            Text("workout.cardio.pace \(WorkoutText.clock(pace)) \(speed.formatted(.number.precision(.fractionLength(1))))")
                .font(.subheadline.weight(.heavy).monospacedDigit())
                .foregroundStyle(Color.fadioVioletText)
        }
        Button(showsDetails ? LocalizedStringKey("workout.details.hide") : LocalizedStringKey("workout.details.show")) {
            withAnimation(FadioMotion.snappy) { showsDetails.toggle() }
        }
        .buttonStyle(LiveLinkStyle())
        .accessibilityIdentifier("workout.cardio.details")
        if showsDetails { details(lap) }

        if (lap.durationSec ?? 0) > 0 {
            Button("workout.cardio.save") { Task { await engine.complete(exerciseID: exercise.id, setID: lap.id) } }
                .buttonStyle(.fadioPrimary)
                .accessibilityIdentifier("workout.cardio.save")
            Button("workout.cardio.resumeTimer") { start(lap) }
                .buttonStyle(LiveQuietStyle(minHeight: 48))
        } else {
            if exercise.completedLaps.isEmpty, let previous = exercise.previous?.cardio {
                Button {
                    engine.applyPreviousCardio(exerciseID: exercise.id, setID: lap.id)
                    Haptics.tap()
                } label: {
                    Text("workout.cardio.previous \(WorkoutText.lap(previous))").multilineTextAlignment(.leading)
                }
                .buttonStyle(LiveLinkStyle())
            }
            Button { wheel = .goal } label: {
                HStack {
                    Text("workout.cardio.goal").foregroundStyle(Color.fadioInk)
                    Spacer(minLength: FadioSpacing.xs)
                    Group {
                        if let goal = lap.goalSec { Text(verbatim: WorkoutText.clock(goal)) } else { Text("workout.cardio.goal.none") }
                    }
                    .foregroundStyle(Color.fadioVioletText)
                    .monospacedDigit()
                }
                .font(.body.weight(.semibold))
                .padding(.horizontal, FadioSpacing.s)
                .frame(minHeight: 50)
                .background(Color.fadioSurface2, in: RoundedRectangle(cornerRadius: FadioRadius.control, style: .continuous))
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("workout.cardio.goal")
            Button("workout.cardio.start") { start(lap) }
                .buttonStyle(.fadioPrimary)
                .accessibilityIdentifier("workout.cardio.start")
            if !exercise.completedLaps.isEmpty {
                Button("workout.cardio.noMore") { Task { await engine.deleteSet(exerciseID: exercise.id, setID: lap.id) } }
                    .buttonStyle(LiveQuietStyle(minHeight: 48))
            }
        }
    }

    @ViewBuilder
    private func details(_ lap: LiveSet) -> some View {
        Grid(horizontalSpacing: FadioSpacing.xs, verticalSpacing: FadioSpacing.s) {
            if exercise.asksSlope {
                GridRow {
                    number("workout.cardio.slope", lap.inclinePct, range: 0...40) { value in edit(lap) { $0.inclinePct = value } }
                    number("workout.cardio.climb", lap.elevationGainM, whole: true) { value in edit(lap) { $0.elevationGainM = value } }
                }
            }
            GridRow {
                number("workout.cardio.avgHr", lap.avgHr, whole: true, hint: String(localized: "workout.cardio.bpm"), range: 0...250) { value in edit(lap) { $0.avgHr = value } }
                number("workout.cardio.maxHr", lap.maxHr, whole: true, hint: String(localized: "workout.cardio.bpm"), range: 0...250) { value in edit(lap) { $0.maxHr = value } }
            }
        }
        number("workout.flow.effort", lap.rpe, hint: String(localized: "workout.field.optional"), range: 0...10) { value in edit(lap) { $0.rpe = value } }
    }

    private func number(_ title: LocalizedStringKey, _ value: Double?, whole: Bool = false, hint: String = "0",
                        range: ClosedRange<Double> = 0...10_000, commit: @escaping (Double?) -> Void) -> some View {
        LiveLabeledField(title: title) {
            LiveNumberField(label: title, value: value, isWhole: whole, placeholder: hint, range: range, commit: commit)
        }
    }

    private var zero: String { 0.0.formatted(.number.precision(.fractionLength(1))) }

    private func edit(_ lap: LiveSet, _ change: @escaping (inout LiveSet) -> Void) {
        Task { await engine.edit(exerciseID: exercise.id, setID: lap.id, change) }
    }

    private func start(_ lap: LiveSet) {
        Haptics.tap()
        Task { await engine.startCardio(exerciseID: exercise.id, setID: lap.id) }
    }
}

/// Le chrono du cardio en cours, et la fête quand l'objectif est atteint. Le temps continue jusqu'à « Terminé ».
private struct CardioRunning: View {
    let engine: LiveWorkoutModel
    let timer: CardioTimer

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var celebration = 0
    @State private var isCelebrating = false

    var body: some View {
        VStack(spacing: FadioSpacing.m) {
            TimelineView(.periodic(from: .now, by: 1)) { context in ring(at: context.date) }
                .frame(width: 210, height: 210)
                .scaleEffect(isCelebrating && !reduceMotion ? 1.06 : 1)
                .animation(.bouncy(duration: 0.5), value: isCelebrating)
                .background { if isCelebrating && !reduceMotion { GoalWaves().id(celebration) } }
                .overlay { if isCelebrating && !reduceMotion { GoalConfetti().id(celebration) } }
                .overlay(alignment: .bottomTrailing) {
                    if isCelebrating {
                        MascotView(pose: .celebrate, size: 92)
                            .offset(x: 46, y: 20)
                            .transition(reduceMotion ? .opacity : .scale(scale: 0.4).combined(with: .opacity))
                    }
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, FadioSpacing.s)
            HStack(spacing: FadioSpacing.xs) {
                Button(timer.isPaused ? LocalizedStringKey("workout.cardio.resume") : LocalizedStringKey("workout.cardio.pause")) {
                    Haptics.tap()
                    Task { await engine.toggleCardioPause() }
                }
                .buttonStyle(LiveQuietStyle(minHeight: 54))
                Button("workout.cardio.stop") {
                    Haptics.success()
                    engine.stopCardio()
                }
                .buttonStyle(.fadioPrimary)
                .accessibilityIdentifier("workout.cardio.stop")
            }
        }
        .task(id: timer.goalDate) { await waitForGoal() }
    }

    private func ring(at now: Date) -> some View {
        let elapsed = timer.elapsed(at: now)
        let reached = timer.goalReached(at: now)
        return ZStack {
            Circle().stroke(Color.fadioTrack, lineWidth: 12)
            Circle()
                .trim(from: 0, to: timer.fraction(at: now))
                .stroke(reached ? Color.fadioSuccess : Color.fadioViolet, style: StrokeStyle(lineWidth: 12, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .animation(reduceMotion ? nil : .linear(duration: 1), value: now)
            VStack(spacing: 2) {
                Text(verbatim: WorkoutText.clock(elapsed.rounded(.down)))
                    .font(.system(size: 46, weight: .heavy, design: .rounded))
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                Text(verbatim: WorkoutText.cardioStatus(timer, now: now))
                    .font(.subheadline.weight(.semibold).monospacedDigit())
                    .foregroundStyle(reached ? Color.fadioSuccessText : Color.fadioInk2)
                    .multilineTextAlignment(.center)
            }
            .padding(.horizontal, 22)
        }
        .padding(6)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: WorkoutText.cardioStatus(timer, now: now)))
        .accessibilityValue(Text(verbatim: WorkoutText.clock(elapsed.rounded(.down))))
    }

    /// La fête ne se joue qu'au moment où l'objectif tombe, écran ouvert ; en rouvrant plus tard, l'anneau est simplement vert.
    private func waitForGoal() async {
        guard let date = timer.goalDate else { return }
        let left = date.timeIntervalSinceNow
        guard left > 0 else { return }
        try? await Task.sleep(for: .seconds(left))
        guard !Task.isCancelled, Date.now.timeIntervalSince(date) < 5 else { return }
        Haptics.success()
        celebration += 1
        withAnimation(reduceMotion ? .easeInOut : .bouncy) { isCelebrating = true }
        try? await Task.sleep(for: .seconds(4))
        withAnimation(.easeOut) { isCelebrating = false }
    }
}

/// Deux ondes vertes qui partent de l'anneau.
private struct GoalWaves: View {
    @State private var isOpen = false

    var body: some View {
        ZStack {
            ForEach(0..<2, id: \.self) { index in
                Circle()
                    .stroke(Color.fadioSuccess, lineWidth: 5)
                    .scaleEffect(isOpen ? 1.45 : 0.95)
                    .opacity(isOpen ? 0 : 0.7)
                    .animation(.easeOut(duration: 1.1).delay(Double(index) * 0.25), value: isOpen)
            }
        }
        .onAppear { isOpen = true }
        .accessibilityHidden(true)
        .allowsHitTesting(false)
    }
}

/// Vingt-deux confettis autour de l'anneau.
private struct GoalConfetti: View {
    @State private var isOpen = false
    private static let colors: [Color] = [.fadioViolet, .fadioSuccess, .fadioCoral, .fadioAmber]

    var body: some View {
        ZStack {
            ForEach(0..<22, id: \.self) { index in
                let angle = Double(index) / 22 * 2 * Double.pi
                let radius = 120 + Double(index % 3) * 28
                RoundedRectangle(cornerRadius: 2)
                    .fill(Self.colors[index % 4])
                    .frame(width: 8, height: 13)
                    .rotationEffect(.degrees(isOpen ? Double(index) * 77 : 0))
                    .offset(x: isOpen ? cos(angle) * radius : 0, y: isOpen ? sin(angle) * radius : 0)
                    .opacity(isOpen ? 0 : 1)
                    .animation(.easeOut(duration: 1.3).delay(Double(index % 4) * 0.04), value: isOpen)
            }
        }
        .onAppear { isOpen = true }
        .accessibilityHidden(true)
        .allowsHitTesting(false)
    }
}
