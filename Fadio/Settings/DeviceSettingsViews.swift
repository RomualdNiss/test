import SwiftUI
import FadioFeatures

// Réglages gardés sur cet iPhone (lot Profil de la refonte) : rappels, suivi du cycle, mode vacances.
// Aucune route serveur n'existe pour eux : chaque écran le dit, et rien ne quitte l'appareil.

// MARK: Rappels

struct RemindersView: View {
    let model: DeviceProfileModel

    var body: some View {
        Form {
            Section {
                ForEach(ReminderKind.allCases, id: \.self) { kind in
                    Toggle(isOn: binding(kind)) {
                        SettingsRowLabel(SettingsDeviceText.reminder(kind), symbol: SettingsDeviceText.reminderSymbol(kind),
                                         color: SettingsDeviceText.reminderColor(kind))
                    }
                }
            } header: {
                Text("settings.reminders.section")
            } footer: {
                YouOnDeviceNote()
            }
            .listRowBackground(Color.fadioSurface)
            Section {
                Toggle("settings.reminders.quietHours", isOn: Binding(
                    get: { model.reminders.quietHours },
                    set: { value in
                        var reminders = model.reminders
                        reminders.quietHours = value
                        model.update(reminders: reminders)
                    }
                ))
                .frame(minHeight: 44)
            } footer: {
                Text("settings.reminders.quietHours.footer")
            }
            .listRowBackground(Color.fadioSurface)
            Section {
                HStack(alignment: .top, spacing: FadioSpacing.s) {
                    FadioIconBadge(systemName: "bell.slash", color: .fadioAmber)
                    VStack(alignment: .leading, spacing: FadioSpacing.xxs) {
                        YouTag(text: "you.tag.soon", color: .fadioAmber, textColor: .fadioAmberText)
                        Text("settings.reminders.soon")
                            .font(.subheadline)
                            .foregroundStyle(Color.fadioInk2)
                    }
                }
                .accessibilityElement(children: .combine)
            }
            .listRowBackground(Color.fadioSurface)
        }
        .settingsFormStyle()
        .navigationTitle(Text("settings.reminders.title"))
        .navigationBarTitleDisplayMode(.inline)
    }

    private func binding(_ kind: ReminderKind) -> Binding<Bool> {
        Binding(
            get: { model.reminders.isOn(kind) },
            set: { value in
                var reminders = model.reminders
                reminders.set(kind, on: value)
                model.update(reminders: reminders)
            }
        )
    }
}

// MARK: Cycle

struct CycleView: View {
    let model: DeviceProfileModel
    @Environment(\.fadioContext) private var context
    @State private var confirmingClear = false

    var body: some View {
        Form {
            Section {
                Toggle("settings.cycle.enabled", isOn: Binding(
                    get: { model.cycle.enabled },
                    set: { value in
                        var cycle = model.cycle
                        cycle.enabled = value
                        model.update(cycle: cycle)
                    }
                ))
                .frame(minHeight: 44)
            } footer: {
                VStack(alignment: .leading, spacing: FadioSpacing.xxs) {
                    Text("settings.cycle.footer")
                    YouOnDeviceNote()
                }
            }
            .listRowBackground(Color.fadioSurface)
            if model.cycle.enabled {
                Section("settings.cycle.section") {
                    DatePicker("settings.cycle.lastStart", selection: lastStartBinding,
                               in: ...context.startOfDay(context.today), displayedComponents: .date)
                        .frame(minHeight: 44)
                    Stepper(value: lengthBinding(\.cycleLength), in: CycleSettings.cycleRange) {
                        LabeledContent("settings.cycle.length") {
                            Text("you.days \(model.cycle.cycleLength)")
                        }
                    }
                    Stepper(value: lengthBinding(\.periodLength), in: CycleSettings.periodRange) {
                        LabeledContent("settings.cycle.periodLength") {
                            Text("you.days \(model.cycle.periodLength)")
                        }
                    }
                }
                .listRowBackground(Color.fadioSurface)
                if let status = model.cycleStatus(today: context.today) {
                    Section("settings.cycle.today") {
                        statusRows(status)
                        phaseStrip(current: status.phase)
                    }
                    .listRowBackground(Color.fadioSurface)
                } else {
                    Section {
                        Text("settings.cycle.needsDate")
                            .foregroundStyle(Color.fadioInk2)
                    }
                    .listRowBackground(Color.fadioSurface)
                }
            }
            if model.cycle.enabled || model.cycle.lastPeriodStart != nil {
                Section {
                    Button("settings.cycle.clear", role: .destructive) { confirmingClear = true }
                        .frame(minHeight: 44)
                }
                .listRowBackground(Color.fadioSurface)
            }
        }
        .settingsFormStyle()
        .navigationTitle(Text("settings.cycle.title"))
        .navigationBarTitleDisplayMode(.inline)
        .confirmationDialog("settings.cycle.clear.confirm", isPresented: $confirmingClear, titleVisibility: .visible) {
            Button("settings.cycle.clear", role: .destructive) { model.clearCycle() }
            Button("action.cancel", role: .cancel) {}
        }
    }

    private var lastStartBinding: Binding<Date> {
        Binding(
            get: { context.startOfDay(model.cycle.lastPeriodStart ?? context.today) },
            set: { date in
                var cycle = model.cycle
                cycle.lastPeriodStart = DayKey(date: date, timeZone: context.timeZone())
                model.update(cycle: cycle)
            }
        )
    }

    private func lengthBinding(_ path: WritableKeyPath<CycleSettings, Int>) -> Binding<Int> {
        Binding(
            get: { model.cycle[keyPath: path] },
            set: { value in
                var cycle = model.cycle
                cycle[keyPath: path] = value
                model.update(cycle: cycle)
            }
        )
    }

    @ViewBuilder
    private func statusRows(_ status: CycleStatus) -> some View {
        LabeledContent("settings.cycle.day") {
            Text(status.dayOfCycle, format: .number)
                .monospacedDigit()
        }
        LabeledContent("settings.cycle.phase") {
            Text(SettingsDeviceText.phase(status.phase))
        }
        LabeledContent("settings.cycle.next") {
            Text(context.startOfDay(status.nextPeriod), format: dayStyle)
        }
    }

    private var dayStyle: Date.FormatStyle {
        var style = Date.FormatStyle.dateTime.weekday(.wide).day().month(.wide)
        style.timeZone = context.timeZone()
        return style
    }

    /// La frise des phases, largeur proportionnelle à leur durée ; la phase du jour est pleine.
    private func phaseStrip(current: CyclePhase) -> some View {
        let spans = CycleRules.spans(model.cycle)
        return VStack(alignment: .leading, spacing: FadioSpacing.xs) {
            GeometryReader { proxy in
                let total = max(spans.reduce(0) { $0 + $1.days }, 1)
                HStack(spacing: 2) {
                    ForEach(spans) { span in
                        RoundedRectangle(cornerRadius: 4, style: .continuous)
                            .fill(SettingsDeviceText.phaseColor(span.phase).opacity(span.phase == current ? 1 : 0.3))
                            .frame(width: max(proxy.size.width * CGFloat(span.days) / CGFloat(total) - 2, 2))
                    }
                }
            }
            .frame(height: 12)
            .accessibilityHidden(true)
            HStack(spacing: FadioSpacing.s) {
                ForEach(spans) { span in
                    HStack(spacing: FadioSpacing.xxs) {
                        Circle().fill(SettingsDeviceText.phaseColor(span.phase)).frame(width: 8, height: 8)
                        Text(SettingsDeviceText.phase(span.phase))
                    }
                }
            }
            .font(.caption2.weight(.semibold))
            .foregroundStyle(Color.fadioInk2)
        }
        .padding(.vertical, FadioSpacing.xxs)
    }
}

// MARK: Vacances

struct VacationView: View {
    let model: DeviceProfileModel
    @Environment(\.fadioContext) private var context
    @State private var start = Date()
    @State private var end = Date()
    @State private var didLoad = false

    private var startDay: DayKey { DayKey(date: start, timeZone: context.timeZone()) }
    private var endDay: DayKey { DayKey(date: end, timeZone: context.timeZone()) }
    private var isValid: Bool { VacationRules.isValid(start: startDay, end: endDay, today: context.today) }

    var body: some View {
        Form {
            Section {
                HStack(alignment: .top, spacing: FadioSpacing.s) {
                    MascotView(pose: .tip, size: 56)
                    Text("settings.vacation.intro")
                        .font(.subheadline)
                        .foregroundStyle(Color.fadioInk2)
                }
            } footer: {
                YouOnDeviceNote()
            }
            .listRowBackground(Color.fadioSurface)
            Section {
                LabeledContent("settings.vacation.status") {
                    stateText
                        .foregroundStyle(model.vacationState(today: context.today) == .active ? Color.fadioSkyText : Color.fadioInk2)
                }
            }
            .listRowBackground(Color.fadioSurface)
            Section {
                DatePicker("settings.vacation.start", selection: $start, displayedComponents: .date)
                    .frame(minHeight: 44)
                DatePicker("settings.vacation.end", selection: $end, in: start..., displayedComponents: .date)
                    .frame(minHeight: 44)
                Button("settings.vacation.save") {
                    model.update(vacation: VacationSettings(start: startDay, end: endDay))
                    Haptics.success()
                }
                .frame(minHeight: 44)
                .disabled(!isValid)
            } header: {
                Text("settings.vacation.period")
            } footer: {
                if !isValid {
                    Text("settings.vacation.invalid")
                }
            }
            .listRowBackground(Color.fadioSurface)
            if model.vacationState(today: context.today) != .off {
                Section {
                    Button("settings.vacation.stop", role: .destructive) {
                        model.update(vacation: VacationSettings())
                    }
                    .frame(minHeight: 44)
                }
                .listRowBackground(Color.fadioSurface)
            }
        }
        .settingsFormStyle()
        .navigationTitle(Text("settings.vacation.title"))
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            guard !didLoad else { return }
            didLoad = true
            let today = context.today
            start = context.startOfDay(model.vacation.start ?? today)
            end = context.startOfDay(model.vacation.end ?? today.adding(days: 7))
        }
    }

    private var stateText: Text {
        let style: Date.FormatStyle = {
            var style = Date.FormatStyle.dateTime.day().month(.abbreviated)
            style.timeZone = context.timeZone()
            return style
        }()
        switch model.vacationState(today: context.today) {
        case .off, .past:
            return Text("settings.vacation.state.off")
        case .scheduled:
            let from = model.vacation.start.map { context.startOfDay($0).formatted(style) } ?? ""
            return Text("settings.vacation.state.scheduled \(from)")
        case .active:
            let until = model.vacation.end.map { context.startOfDay($0).formatted(style) } ?? ""
            return Text("settings.vacation.state.active \(until)")
        }
    }
}

// MARK: Textes

enum SettingsDeviceText {
    static func reminder(_ kind: ReminderKind) -> LocalizedStringKey {
        switch kind {
        case .water: return "settings.reminders.water"
        case .meals: return "settings.reminders.meals"
        case .workout: return "settings.reminders.workout"
        case .weighIn: return "settings.reminders.weighIn"
        case .reports: return "settings.reminders.reports"
        case .friends: return "settings.reminders.friends"
        }
    }

    static func reminderSymbol(_ kind: ReminderKind) -> String {
        switch kind {
        case .water: return "drop.fill"
        case .meals: return "fork.knife"
        case .workout: return "dumbbell.fill"
        case .weighIn: return "scalemass.fill"
        case .reports: return "chart.bar.doc.horizontal"
        case .friends: return "person.2.fill"
        }
    }

    static func reminderColor(_ kind: ReminderKind) -> Color {
        switch kind {
        case .water: return .fadioSky
        case .meals: return .fadioViolet
        case .workout: return .fadioCoral
        case .weighIn: return .fadioViolet
        case .reports: return .fadioViolet
        case .friends: return .fadioAmber
        }
    }

    static func phase(_ phase: CyclePhase) -> LocalizedStringKey {
        switch phase {
        case .menstrual: return "settings.cycle.phase.menstrual"
        case .follicular: return "settings.cycle.phase.follicular"
        case .ovulation: return "settings.cycle.phase.ovulation"
        case .luteal: return "settings.cycle.phase.luteal"
        }
    }

    static func phaseColor(_ phase: CyclePhase) -> Color {
        switch phase {
        case .menstrual: return .fadioCoral
        case .follicular: return .fadioSky
        case .ovulation: return .fadioViolet
        case .luteal: return .fadioAmber
        }
    }
}
