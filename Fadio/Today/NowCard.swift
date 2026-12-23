import SwiftUI
import FadioFeatures

/// La carte « Maintenant » : une seule chose à faire, avec son bouton (les 9 règles de `NowRules`).
/// La mascotte du moment est dans l'en-tête d'Aujourd'hui : une seule à l'écran.
struct NowCard: View {
    let item: NowItem
    @Environment(TodayModel.self) private var today
    @Environment(FadioBarModel.self) private var bar
    @Environment(AppRouter.self) private var router

    var body: some View {
        FadioCard(style: .tinted(tint)) {
            HStack(alignment: .top, spacing: FadioSpacing.s) {
                FadioIconBadge(systemName: symbol, color: tint, size: 44)
                VStack(alignment: .leading, spacing: 4) {
                    Text("today.now.eyebrow")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(.fadioInk2)
                        .textCase(.uppercase)
                    Text(verbatim: title)
                        .font(.headline)
                        .foregroundStyle(.fadioInk)
                        .fixedSize(horizontal: false, vertical: true)
                    if let detail {
                        Text(verbatim: detail)
                            .font(.subheadline)
                            .foregroundStyle(.fadioInk2)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            .accessibilityElement(children: .combine)

            if item != .allDone {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: FadioSpacing.xs) { buttons }
                    VStack(alignment: .leading, spacing: FadioSpacing.xs) { buttons }
                }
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
            primary("today.now.action.glass") { bar.addWater(liters: BarParser.glassLiters) }
            secondary("today.now.action.otherAmount") { router.present(.today(.water(day: today.day))) }
        case .dataIssue:
            primary("today.now.action.check") { router.present(.today(.dataQuality)) }
        case .weeklyInsight(let id, let start):
            primary("today.now.action.read") {
                today.memory.markInsightSeen(id)
                router.present(.today(.insight(periodStart: start)))
            }
        case .logRecovery:
            primary("today.now.action.recovery") { router.present(.today(.recovery(day: today.day))) }
        case .allDone:
            EmptyView()
        }
    }

    private func primary(_ key: LocalizedStringKey, action: @escaping () -> Void) -> some View {
        Button {
            Haptics.tap()
            action()
        } label: {
            Text(key).lineLimit(2)
        }
        .buttonStyle(FadioSecondaryButtonStyle(color: tint, textColor: tintText))
    }

    private func secondary(_ key: LocalizedStringKey, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(key).lineLimit(2)
        }
        .buttonStyle(FadioSecondaryButtonStyle(color: .fadioInk3, textColor: .fadioInk))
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
        case .logRecovery: return "bed.double.fill"
        case .allDone: return "checkmark.seal"
        }
    }

    private var tint: Color {
        switch item {
        case .drinkWater: return .fadioSky
        case .dataIssue, .resumeWorkout, .plannedWorkout: return .fadioCoral
        case .allDone: return .fadioSuccess
        default: return .fadioViolet
        }
    }

    /// La même teinte, lisible en texte (≥ 4,5:1).
    private var tintText: Color {
        switch item {
        case .drinkWater: return .fadioSkyText
        case .dataIssue, .resumeWorkout, .plannedWorkout: return .fadioCoralText
        case .allDone: return .fadioSuccessText
        default: return .fadioVioletText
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
        case .logRecovery: return String(localized: "today.now.recovery")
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
        case .logRecovery: return String(localized: "today.now.recovery.detail")
        case .allDone: return String(localized: "today.now.allDone.detail")
        default: return nil
        }
    }
}
