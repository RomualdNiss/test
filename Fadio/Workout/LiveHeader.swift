import SwiftUI
import FadioFeatures

/// Les deux façons de voir la séance : une série à la fois, ou tout le tableau.
enum LiveMode: String, CaseIterable {
    case flow, table

    var title: LocalizedStringKey { self == .flow ? "workout.mode.flow" : "workout.mode.table" }
}

/// L'en-tête de la séance : grand chrono, mannequin, un trait par série. Il se replie quand on fait défiler.
struct LiveHeader: View {
    let state: LiveWorkoutState
    let isCollapsed: Bool
    @Binding var mode: LiveMode
    let minimize: () -> Void
    let end: () -> Void
    let showInfo: () -> Void
    let showMuscles: () -> Void

    var body: some View {
        VStack(spacing: isCollapsed ? FadioSpacing.xs : FadioSpacing.s) {
            HStack(spacing: FadioSpacing.xs) {
                Button(action: minimize) {
                    Image(systemName: "chevron.down")
                        .font(.body.weight(.heavy))
                        .foregroundStyle(Color.fadioInk)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text("workout.minimize"))
                .frame(maxWidth: .infinity, alignment: .leading)
                LiveModeSwitch(mode: $mode)
                Button(action: end) {
                    Text("workout.end")
                        .font(.body.weight(.heavy))
                        .foregroundStyle(Color.fadioVioletText)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("workout.end")
                .frame(maxWidth: .infinity, alignment: .trailing)
            }
            HStack(alignment: .center, spacing: FadioSpacing.s) {
                Button(action: showInfo) { clock }
                    .buttonStyle(.plain)
                    .accessibilityHint(Text("workout.info.hint"))
                    .accessibilityIdentifier("workout.info")
                Spacer(minLength: 0)
                Button(action: showMuscles) {
                    BodyMapView(shares: MuscleFocus.shares(state))
                        .frame(height: isCollapsed ? 42 : 98)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityHint(Text("workout.muscles.hint"))
                .accessibilityIdentifier("workout.muscles")
            }
            .frame(height: isCollapsed ? 44 : 100)
            LiveTicks(groups: state.tickGroups)
                .frame(height: 5)
        }
        .padding(.horizontal, FadioSpacing.l)
        .padding(.bottom, FadioSpacing.s)
        .background(Color.fadioBackground)
    }

    private var clock: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            let elapsed = state.elapsed(at: context.date)
            let layout = isCollapsed ? AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: FadioSpacing.s))
                                     : AnyLayout(VStackLayout(alignment: .leading, spacing: 0))
            layout {
                Text(verbatim: WorkoutText.clock(elapsed.rounded(.down)))
                    .font(.system(size: isCollapsed ? 26 : 58, weight: .heavy, design: .rounded))
                    .monospacedDigit()
                    .tracking(isCollapsed ? -0.5 : -2)
                    .foregroundStyle(state.isPaused ? Color.fadioInk3 : Color.fadioInk)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                Text("workout.header.sets \(state.completedSets) \(String(state.totalSets))")
                    .font(.subheadline.weight(.bold).monospacedDigit())
                    .foregroundStyle(Color.fadioInk2)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .contentShape(Rectangle())
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text("workout.info.title"))
            .accessibilityValue(Text("workout.elapsed \(WorkoutText.duration(elapsed))") + Text(verbatim: ", ")
                                + Text("workout.header.sets \(state.completedSets) \(String(state.totalSets))"))
        }
    }
}

/// « Fil » ou « Feuille », toujours à portée.
private struct LiveModeSwitch: View {
    @Binding var mode: LiveMode
    @Namespace private var selection

    var body: some View {
        HStack(spacing: 0) {
            ForEach(LiveMode.allCases, id: \.self) { item in
                Button {
                    withAnimation(FadioMotion.snappy) { mode = item }
                    Haptics.selection()
                } label: {
                    Text(item.title)
                        .font(.subheadline.weight(.heavy))
                        .foregroundStyle(mode == item ? Color.fadioInk : Color.fadioInk2)
                        .lineLimit(1)
                        .frame(width: 76, height: 34)
                        .background {
                            if mode == item {
                                Capsule().fill(Color.fadioSurface)
                                    .fadioShadow(0.6)
                                    .matchedGeometryEffect(id: "mode", in: selection)
                            }
                        }
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(mode == item ? .isSelected : [])
                .accessibilityIdentifier("workout.mode.\(item.rawValue)")
            }
        }
        .padding(3)
        .background(Color.fadioTrack, in: Capsule())
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Text("workout.mode.label"))
    }
}

/// Un trait par série, groupés par exercice ou superset : violet quand c'est fait, plus clair pour celle en cours.
private struct LiveTicks: View {
    let groups: [LiveTickGroup]

    var body: some View {
        Canvas { context, size in
            let ticks = groups.reduce(0) { $0 + $1.ticks.count }
            guard ticks > 0 else { return }
            // Une séance très longue resserre les écarts plutôt que de perdre des traits.
            let dense = ticks > 30
            let gap: CGFloat = dense ? 1.5 : 3, groupGap: CGFloat = dense ? 5 : 9
            let gaps = gap * CGFloat(ticks - groups.count) + groupGap * CGFloat(groups.count - 1)
            let width = max(1, (size.width - gaps) / CGFloat(ticks))
            var x: CGFloat = 0
            for group in groups {
                for tick in group.ticks {
                    let shape = Path(roundedRect: CGRect(x: x, y: 0, width: width, height: size.height), cornerRadius: size.height / 2)
                    context.fill(shape, with: .color(color(tick)))
                    x += width + gap
                }
                x += groupGap - gap
            }
        }
        .accessibilityHidden(true)
    }

    private func color(_ tick: LiveTickGroup.Tick) -> Color {
        switch tick {
        case .done: return .fadioViolet
        case .current: return Color.fadioViolet.opacity(0.45)
        case .todo: return .fadioTrack
        }
    }
}

/// « Supprimer la séance », toujours confirmé : en bas de la séance, dans ses infos et dans « Terminer ».
/// Une séance prévue où rien n'est fait n'est pas supprimée, elle redevient prévue.
struct DeleteWorkoutButton: View {
    let keepsPlan: Bool
    let action: () -> Void

    @State private var asks = false

    var body: some View {
        Button(role: .destructive) {
            asks = true
        } label: {
            Text(title)
                .font(.subheadline.weight(.bold))
                .foregroundStyle(Color.fadioCoralText)
                .frame(maxWidth: .infinity, minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("workout.delete")
        .confirmationDialog(keepsPlan ? LocalizedStringKey("workout.end.abandon.keepPlan") : LocalizedStringKey("workout.end.abandon.confirm"),
                            isPresented: $asks, titleVisibility: .visible) {
            Button(title, role: .destructive, action: action)
            Button("action.cancel", role: .cancel) {}
        } message: {
            if !keepsPlan { Text("workout.end.abandon.message") }
        }
    }

    private var title: LocalizedStringKey { keepsPlan ? "workout.end.abandon.short" : "workout.end.abandon" }
}

/// Nom et notes de la séance, avec ce qui la concerne en entier : pause, affichage au banc, abandon.
struct LiveInfoSheet: View {
    let engine: LiveWorkoutModel
    @Binding var bench: Bool
    let abandon: () -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var notes = ""
    @State private var isLoaded = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: FadioSpacing.m) {
                    LiveLabeledField(title: "workout.finish.name") {
                        TextField(text: $name, prompt: Text("workout.field.optional")) { Text("workout.finish.name") }
                            .submitLabel(.done)
                    }
                    LiveLabeledField(title: "workout.finish.notes") {
                        TextField(text: $notes, prompt: Text("workout.finish.notes.placeholder"), axis: .vertical) { Text("workout.finish.notes") }
                            .lineLimit(3...8)
                            .padding(.vertical, FadioSpacing.s)
                    }
                    Button {
                        Task { await engine.togglePause() }
                        Haptics.tap()
                    } label: {
                        if engine.state?.isPaused == true {
                            Label("workout.resumeSession", systemImage: "play.fill")
                        } else {
                            Label("workout.pause.session", systemImage: "pause.fill")
                        }
                    }
                    .buttonStyle(LiveQuietStyle(minHeight: 50))
                    Toggle(isOn: $bench) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("workout.benchMode").font(.body.weight(.semibold))
                            Text("workout.benchMode.detail").font(.footnote).foregroundStyle(Color.fadioInk2)
                        }
                    }
                    .tint(Color.fadioViolet)
                    DeleteWorkoutButton(keepsPlan: engine.abandonKeepsPlannedSession) {
                        // Rien à enregistrer pour une séance qui disparaît.
                        isLoaded = false
                        dismiss()
                        abandon()
                    }
                }
                .padding(.horizontal, FadioSpacing.l)
                .padding(.bottom, FadioSpacing.xl)
            }
            .scrollDismissesKeyboard(.interactively)
            .background(Color.fadioSurface)
            .navigationTitle("workout.info.title")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("workout.close") { dismiss() } }
            }
        }
        .presentationDetents([.medium, .large])
        .onAppear {
            guard !isLoaded else { return }
            name = engine.state?.name ?? ""
            notes = engine.state?.notes ?? ""
            isLoaded = true
        }
        .onDisappear {
            guard isLoaded else { return }
            Task { await engine.saveInfo(name: name, notes: notes) }
        }
    }
}
