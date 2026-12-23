import SwiftUI
import FadioFeatures

/// Un bloc d'une séance relue : un exercice seul, ou un superset avec ses exercices A, B, C et le repos du tour.
struct DoneBlockCard: View {
    let block: DoneBlock
    /// Mes séances ouvrent la progression de l'exercice ; celles des autres non.
    var opensProgress = false

    var body: some View {
        FadioCard(spacing: FadioSpacing.s) {
            if block.isGroup {
                HStack(spacing: FadioSpacing.xs) {
                    Label {
                        Text(verbatim: WorkoutText.groupName(memberCount: block.members.count))
                    } icon: {
                        Image(systemName: "link")
                    }
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(Color.fadioCoralText)
                    Spacer(minLength: FadioSpacing.xs)
                    if let rest = block.roundRestSec {
                        RestTag(text: String(localized: "workout.round.rest \(WorkoutText.clock(rest))"))
                    }
                }
                .accessibilityElement(children: .combine)
            }
            ForEach(block.members) { member in
                if block.isGroup, member.id != block.members.first?.id { Divider().overlay(Color.fadioLine) }
                exercise(member)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(block.isGroup ? "workout-block-group" : "workout-block-single")
    }

    private func exercise(_ member: DoneBlock.Member) -> some View {
        let exercise = member.exercise
        return VStack(alignment: .leading, spacing: FadioSpacing.xs) {
            HStack(spacing: FadioSpacing.s) {
                if block.isGroup {
                    Text(verbatim: member.letter)
                        .font(.subheadline.weight(.heavy))
                        .foregroundStyle(.white)
                        .frame(width: 32, height: 32)
                        .background(Color.fadioCoral, in: Circle())
                } else {
                    if exercise.sets.first?.isTimed == true {
                        FadioIconBadge(systemName: "figure.run", color: .fadioSky, size: 32)
                    } else {
                        FadioIconBadge(systemName: "dumbbell.fill", color: .fadioCoral, size: 32)
                    }
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: exercise.name)
                        .font(.headline)
                        .foregroundStyle(Color.fadioInk)
                        .accessibilityAddTraits(.isHeader)
                    if block.roundRestSec == nil, let rest = exercise.sharedRestSec, exercise.sets.count > 1 || block.isGroup {
                        RestTag(text: String(localized: "workout.restShort \(WorkoutText.clock(rest))"))
                    }
                }
                Spacer(minLength: FadioSpacing.xs)
                if opensProgress, let exerciseId = exercise.exerciseId {
                    NavigationLink(value: WorkoutSheet.exercise(exerciseId: exerciseId, name: exercise.name)) {
                        Image(systemName: "chart.line.uptrend.xyaxis")
                            .font(.subheadline.weight(.bold))
                            .foregroundStyle(Color.fadioVioletText)
                            .frame(width: 44, height: 44)
                            .background(Color.fadioViolet.opacity(0.12), in: Circle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(Text("workout.progress.open"))
                }
            }
            ForEach(exercise.sets) { set in
                DoneSetRow(number: set.id + 1, set: set, rest: exercise.rest(of: set), isOnly: exercise.sets.count == 1)
            }
        }
    }
}

private struct RestTag: View {
    let text: String

    var body: some View {
        Label {
            Text(verbatim: text)
        } icon: {
            Image(systemName: "timer")
        }
        .font(.caption.weight(.semibold).monospacedDigit())
        .foregroundStyle(Color.fadioInk2)
    }
}

/// Une série : « 80 kg × 8 », ou pour le cardio la distance et la durée avec l'allure, le cœur et les calories dessous.
private struct DoneSetRow: View {
    let number: Int
    let set: DoneSet
    let rest: Double?
    /// Une course d'un seul tenant n'est pas « Série 1 ».
    let isOnly: Bool

    private var checkSymbol: String { self.set.isCompleted ? "checkmark.circle.fill" : "circle" }

    var body: some View {
        HStack(spacing: FadioSpacing.s) {
            if !(isOnly && set.isTimed) {
                Text(verbatim: String(number))
                    .font(.subheadline.weight(.bold).monospacedDigit())
                    .foregroundStyle(Color.fadioInk2)
                    .frame(width: 28, height: 28)
                    .background(Color.fadioSurface2, in: Circle())
                    .accessibilityHidden(true)
            }
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: FadioSpacing.xs) {
                    Text(verbatim: WorkoutText.performance(set))
                        .font(.body.weight(.semibold).monospacedDigit())
                        .foregroundStyle(set.isCompleted ? Color.fadioInk : Color.fadioInk3)
                    if set.type != .normal {
                        Text(verbatim: WorkoutText.setType(set.type))
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(Color.fadioSkyText)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Color.fadioSky.opacity(0.15), in: Capsule())
                    }
                }
                let details = WorkoutText.performanceDetails(set)
                if !details.isEmpty {
                    Text(verbatim: details.joined(separator: " · "))
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(Color.fadioInk2)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: FadioSpacing.xs)
            if let rpe = set.rpe, rpe > 0 {
                Text("workout.set.rpe \(Format.whole(rpe))")
                    .font(.caption.weight(.semibold).monospacedDigit())
                    .foregroundStyle(Color.fadioCoralText)
            }
            if let rest {
                RestTag(text: WorkoutText.clock(rest))
                    .accessibilityLabel(Text("workout.restShort \(WorkoutText.clock(rest))"))
            }
            Image(systemName: checkSymbol)
                .foregroundStyle(set.isCompleted ? Color.fadioSuccessText : Color.fadioInk3)
                .accessibilityHidden(true)
        }
        .frame(minHeight: 44)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(Text("workout.set.number \(number)") + Text(verbatim: ", ")
            + Text(verbatim: ([WorkoutText.performance(set)] + WorkoutText.performanceDetails(set)).joined(separator: ", ")))
    }
}
