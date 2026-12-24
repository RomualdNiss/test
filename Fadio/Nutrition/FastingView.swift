import SwiftUI
import FadioFeatures

/// Le jeûne intermittent (maquette `fastHTML`), synchronisé avec le compte dès que le serveur le permet.
/// Un écran sobre : un plan, un anneau avec le temps écrit, commencer / terminer, l'historique.
struct FastingView: View {
    @Environment(NutritionMemory.self) private var memory
    @Environment(\.fadioContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize

    @State private var editingStart = false
    @State private var newStart = Date()
    @State private var confirmEnd = false
    @ScaledMetric(relativeTo: .largeTitle) private var ringSize: CGFloat = 200

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: FadioSpacing.m) {
                    planPicker
                    TimelineView(.periodic(from: .now, by: 30)) { timeline in
                        current(now: timeline.date)
                    }
                    history
                    VStack(alignment: .leading, spacing: FadioSpacing.xs) {
                        if memory.isFastingShared {
                            Label("nutrition.fasting.synced", systemImage: "arrow.triangle.2.circlepath")
                        } else {
                            Label("nutrition.device.note", systemImage: "iphone")
                        }
                        Text("nutrition.fasting.caution")
                    }
                    .font(.footnote)
                    .foregroundStyle(.fadioInk2)
                }
                .padding(FadioSpacing.m)
            }
            .background(Color.fadioBackground.ignoresSafeArea())
            .navigationTitle(Text("nutrition.fasting.title"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("action.done") { dismiss() }
                }
            }
            .sheet(isPresented: $editingStart) { startEditor }
            .confirmationDialog("nutrition.fasting.end.title", isPresented: $confirmEnd, titleVisibility: .visible) {
                Button("nutrition.fasting.end.action", role: .destructive) {
                    if memory.endFast(at: context.now()) != nil { Haptics.success() }
                }
            }
        }
    }

    // MARK: Plan

    private var planPicker: some View {
        VStack(alignment: .leading, spacing: FadioSpacing.xs) {
            FadioSectionHeader("nutrition.fasting.plan")
            Picker("nutrition.fasting.plan", selection: planBinding) {
                ForEach(FastingPlan.allCases, id: \.self) { plan in
                    Text(verbatim: plan.rawValue).tag(plan)
                }
            }
            .pickerStyle(.segmented)
            Text("nutrition.fasting.plan.detail \(Format.whole(memory.fastingPlan.fastingHours)) \(Format.whole(memory.fastingPlan.eatingHours))")
                .font(.footnote)
                .foregroundStyle(.fadioInk2)
        }
    }

    private var planBinding: Binding<FastingPlan> {
        Binding(get: { memory.fastingPlan }, set: { memory.setFastingPlan($0); Haptics.selection() })
    }

    // MARK: Jeûne en cours

    @ViewBuilder
    private func current(now: Date) -> some View {
        FadioCard {
            if let session = memory.fasting {
                let parts = session.elapsedParts(at: now)
                let reached = session.isGoalReached(at: now)
                ZStack {
                    FadioRing(progress: session.progress(at: now), color: reached ? .fadioSuccess : .fadioViolet, lineWidth: 16)
                    VStack(spacing: 2) {
                        Text("nutrition.fasting.elapsed \(parts.hours) \(parts.minutes)")
                            .font(.title.weight(.heavy).monospacedDigit())
                            .foregroundStyle(.fadioInk)
                            .minimumScaleFactor(0.6)
                            .lineLimit(1)
                        Text("nutrition.fasting.goal \(Format.whole(session.plan.fastingHours))")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.fadioInk2)
                    }
                    .padding(FadioSpacing.m)
                }
                .frame(width: ringSize, height: ringSize)
                .frame(maxWidth: .infinity)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(Text("nutrition.fasting.title"))
                .accessibilityValue(Text("nutrition.fasting.a11y \(parts.hours) \(parts.minutes) \(Format.whole(session.plan.fastingHours))"))

                Group {
                    Text("nutrition.fasting.started \(session.start.formatted(date: .omitted, time: .shortened))")
                    if reached {
                        Text("nutrition.fasting.reached")
                            .foregroundStyle(.fadioSuccessText)
                    } else {
                        Text("nutrition.fasting.until \(session.targetEnd.formatted(date: .omitted, time: .shortened))")
                    }
                }
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.fadioInk2)

                ViewThatFits(in: .horizontal) {
                    HStack(spacing: FadioSpacing.xs) { runningButtons(session) }
                    VStack(alignment: .leading, spacing: FadioSpacing.xs) { runningButtons(session) }
                }
            } else {
                HStack(spacing: FadioSpacing.s) {
                    FadioIconBadge(systemName: "moon.fill", color: .fadioViolet, size: 40)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("nutrition.fasting.idle")
                            .font(.headline)
                        Text("nutrition.fasting.idle.detail \(memory.fastingPlan.rawValue)")
                            .font(.subheadline)
                            .foregroundStyle(.fadioInk2)
                    }
                }
                .accessibilityElement(children: .combine)
                Button {
                    memory.startFast(at: context.now())
                    Haptics.success()
                } label: {
                    Text("nutrition.fasting.start")
                }
                .buttonStyle(.fadioPrimary)
            }
        }
    }

    @ViewBuilder
    private func runningButtons(_ session: FastingSession) -> some View {
        Button {
            confirmEnd = true
        } label: {
            Text("nutrition.fasting.end")
        }
        .buttonStyle(.fadioSecondary)
        Button {
            newStart = session.start
            editingStart = true
        } label: {
            Text("nutrition.fasting.changeStart")
        }
        .buttonStyle(FadioSecondaryButtonStyle(color: .fadioInk3, textColor: .fadioInk2))
    }

    private var startEditor: some View {
        NavigationStack {
            Form {
                DatePicker("nutrition.fasting.startTime", selection: $newStart,
                           in: context.now().addingTimeInterval(-48 * 3_600)...context.now(),
                           displayedComponents: [.date, .hourAndMinute])
                .listRowBackground(Color.fadioSurface)
            }
            .fadioGroupedBackground()
            .navigationTitle(Text("nutrition.fasting.changeStart"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("action.cancel") { editingStart = false }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("nutrition.edit.save") {
                        memory.changeFastStart(to: newStart, now: context.now())
                        editingStart = false
                    }
                }
            }
        }
        .presentationDetents([.medium])
    }

    // MARK: Historique

    @ViewBuilder
    private var history: some View {
        let sessions = Array(memory.fastingHistory.prefix(7))
        if !sessions.isEmpty {
            VStack(alignment: .leading, spacing: FadioSpacing.xs) {
                FadioSectionHeader("nutrition.fasting.history")
                FadioCard(spacing: 0) {
                    ForEach(Array(sessions.enumerated()), id: \.offset) { entry in
                        historyRow(entry.element)
                        if entry.offset < sessions.count - 1 {
                            Divider().overlay(Color.fadioLine)
                        }
                    }
                }
            }
        }
    }

    private func historyRow(_ session: FastingSession) -> some View {
        let end = session.end ?? session.start
        let parts = session.elapsedParts(at: end)
        let reached = session.isGoalReached(at: end)
        return HStack(spacing: FadioSpacing.s) {
            Image(systemName: historySymbol(reached))
                .foregroundStyle(reached ? Color.fadioSuccess : Color.fadioInk3)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(session.start, format: .dateTime.weekday(.wide).day().month(.wide))
                    .font(.subheadline.weight(.semibold))
                Text(verbatim: session.plan.rawValue)
                    .font(.caption)
                    .foregroundStyle(.fadioInk2)
            }
            Spacer(minLength: 4)
            Text("nutrition.fasting.duration \(parts.hours) \(parts.minutes)")
                .font(.subheadline.weight(.bold).monospacedDigit())
                .foregroundStyle(reached ? Color.fadioSuccessText : Color.fadioInk)
        }
        .frame(minHeight: 48)
        .accessibilityElement(children: .combine)
    }

    private func historySymbol(_ reached: Bool) -> String {
        if reached { return "checkmark.circle.fill" }
        return "circle.dashed"
    }
}
