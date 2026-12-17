import SwiftUI
import FadioFeatures

/// La carte « Maintenant » : une seule chose à faire, avec son bouton.
struct NowCard: View {
    let item: NowItem
    @Environment(TodayModel.self) private var today
    @Environment(AppRouter.self) private var router

    var body: some View {
        TodayCard {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: symbol)
                    .font(.title2.weight(.semibold))
                    .foregroundStyle(tint)
                    .frame(width: 44, height: 44)
                    .background(tint.opacity(0.15), in: Circle())
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 4) {
                    Text("today.now.eyebrow")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(.secondary)
                        .textCase(.uppercase)
                    Text(verbatim: title)
                        .font(.headline)
                        .fixedSize(horizontal: false, vertical: true)
                    if let detail {
                        Text(verbatim: detail)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            .accessibilityElement(children: .combine)

            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) { buttons }
                VStack(alignment: .leading, spacing: 8) { buttons }
            }
        }
    }

    @ViewBuilder
    private var buttons: some View {
        switch item {
        case .resumeWorkout(let session):
            primary("today.now.action.resume") { router.startWorkout(.resume(sessionId: session.id)) }
        case .reviewDraft(let id):
            primary("today.now.action.review") { router.present(.today(.draft(id: id))) }
        case .weighIn:
            primary("today.now.action.weigh") { router.present(.today(.weight(day: today.day))) }
        case .logMeal(let slot):
            primary("today.now.action.addMeal") { router.present(.nutrition(.logMeal(day: today.day, slotKey: slot, query: nil))) }
            secondary("today.now.action.photo") { router.present(.nutrition(.camera(day: today.day, slotKey: slot, mode: .auto))) }
        case .plannedWorkout(let session):
            primary("today.now.action.start") { router.startWorkout(.planned(sessionId: session.id)) }
        case .drinkWater:
            primary("today.now.action.glass") { Task { await today.logWater(liters: BarParser.glassLiters) } }
            secondary("today.now.action.otherAmount") { router.present(.today(.water(day: today.day))) }
        case .dataIssue:
            primary("today.now.action.check") { router.present(.today(.dataQuality)) }
        case .weeklyInsight(let id, let start):
            primary("today.now.action.read") {
                today.memory.markInsightSeen(id)
                router.present(.today(.insight(periodStart: start)))
            }
        case .allDone:
            secondary("today.now.action.recovery") { router.present(.today(.recovery(day: today.day))) }
        }
    }

    private func primary(_ key: LocalizedStringKey, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(key).frame(minHeight: 44).padding(.horizontal, 4)
        }
        .buttonStyle(.borderedProminent)
    }

    private func secondary(_ key: LocalizedStringKey, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(key).frame(minHeight: 44).padding(.horizontal, 4)
        }
        .buttonStyle(.bordered)
    }

    private var symbol: String {
        switch item {
        case .resumeWorkout, .plannedWorkout: return "figure.strengthtraining.traditional"
        case .reviewDraft: return "doc.text.magnifyingglass"
        case .weighIn: return "scalemass"
        case .logMeal: return "fork.knife"
        case .drinkWater: return "drop.fill"
        case .dataIssue: return "exclamationmark.shield"
        case .weeklyInsight: return "text.bubble"
        case .allDone: return "checkmark.seal"
        }
    }

    private var tint: Color {
        switch item {
        case .drinkWater: return Color("Sky")
        case .dataIssue: return Color("Coral")
        case .allDone: return Color("Success")
        default: return Color.accentColor
        }
    }

    private var title: String {
        switch item {
        case .resumeWorkout(let s):
            return s.name.map { String(localized: "today.now.resume.named \($0)") } ?? String(localized: "today.now.resume")
        case .reviewDraft: return String(localized: "today.now.draft")
        case .weighIn: return String(localized: "today.now.weighIn")
        case .logMeal(let slot):
            return String(localized: "today.now.meal \(TodayText.slotName(slot, label: today.label(forSlot: slot)))")
        case .plannedWorkout(let s):
            return s.name.map { String(localized: "today.now.planned.named \($0)") } ?? String(localized: "today.now.planned")
        case .drinkWater: return String(localized: "today.now.water")
        case .dataIssue(_, let title): return title ?? String(localized: "today.now.dataIssue")
        case .weeklyInsight: return String(localized: "today.now.insight")
        case .allDone: return String(localized: "today.now.allDone")
        }
    }

    private var detail: String? {
        switch item {
        case .drinkWater(let remaining):
            return remaining.map { String(localized: "today.now.water.remaining \(Format.liters($0))") }
        case .weighIn: return String(localized: "today.now.weighIn.detail")
        case .reviewDraft: return String(localized: "today.now.draft.detail")
        case .dataIssue: return String(localized: "today.now.dataIssue.detail")
        case .allDone: return String(localized: "today.now.allDone.detail")
        default: return nil
        }
    }
}
