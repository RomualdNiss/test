import SwiftUI
import FadioFeatures

// Réglages gardés sur cet iPhone (lot Profil de la refonte) : rappels, suivi du cycle, mode vacances.
// Aucune route serveur n'existe pour eux : chaque écran le dit, et rien ne quitte l'appareil.

// MARK: Notifications

/// Tout ce qui sonne : l'interrupteur général, les amis, la séance en cours, et les rappels en sous-page.
struct NotificationSettingsView: View {
    let model: DeviceProfileModel
    @Environment(AppModel.self) private var app
    @State private var center = ReminderCenter.shared

    /// Allumé seulement si les notifications peuvent vraiment arriver.
    private var isOn: Bool {
        model.notificationsOn && (center.permission == .allowed || center.permission == .unknown)
    }

    var body: some View {
        Form {
            Section {
                Toggle(isOn: Binding(get: { isOn }, set: { model.turnNotifications($0, app: app) })) {
                    SettingsRowLabel("settings.notifications.all", symbol: "bell.badge", color: .fadioViolet)
                }
                // Refusé dans les réglages d'iOS : seul le bouton d'en dessous peut changer quelque chose.
                .disabled(center.permission == .denied)
                .accessibilityIdentifier("settings.notifications.all")
            } footer: {
                Text("settings.notifications.all.footer")
            }
            .listRowBackground(Color.fadioSurface)
            if center.permission == .denied { NotificationStatusSection(model: model) }
            Section {
                ReminderKindToggle(model: model, kind: .friends)
            } footer: {
                Text(RemotePushCenter.isAvailable ? "settings.reminders.friends.footer" : "settings.reminders.friends.soon")
            }
            .disabled(!isOn)
            .listRowBackground(Color.fadioSurface)
            Section {
                alertToggle("settings.alerts.restEnd", symbol: "timer", path: \.restEnd)
                alertToggle("settings.alerts.nextSet", symbol: "bell.and.waves.left.and.right", path: \.nextSet)
                alertToggle("settings.alerts.idle", symbol: "hourglass", path: \.idle)
            } header: {
                Text("settings.alerts.section")
            } footer: {
                Text("settings.alerts.footer")
            }
            .disabled(!isOn)
            .listRowBackground(Color.fadioSurface)
            Section {
                NavigationLink { RemindersView(model: model) } label: {
                    SettingsRowLabel("settings.reminders.title", symbol: "alarm", color: .fadioAmber)
                }
            } footer: {
                Text("settings.reminders.subtitle")
            }
            .listRowBackground(Color.fadioSurface)
        }
        .settingsFormStyle()
        .navigationTitle(Text("settings.notifications.title"))
        .navigationBarTitleDisplayMode(.inline)
        .animation(.default, value: isOn)
        .modifier(NotificationPermissionRefresh())
    }

    private func alertToggle(_ title: LocalizedStringKey, symbol: String, path: WritableKeyPath<WorkoutAlertPreferences, Bool>) -> some View {
        Toggle(isOn: Binding(
            get: { model.workoutAlerts[keyPath: path] },
            set: { value in
                var alerts = model.workoutAlerts
                alerts[keyPath: path] = value
                model.update(workoutAlerts: alerts)
                WorkoutCenter.shared.refreshActivity()
            }
        )) {
            SettingsRowLabel(title, symbol: symbol, color: .fadioCoral)
        }
    }
}

/// Pourquoi rien n'arrive, et le bouton qui le règle ; absent quand tout va bien.
private struct NotificationStatusSection: View {
    let model: DeviceProfileModel
    @Environment(AppModel.self) private var app
    @State private var center = ReminderCenter.shared

    var body: some View {
        switch center.permission {
        case .notAsked:
            card("settings.reminders.permission.ask", action: "settings.reminders.permission.allow")
        case .denied:
            card("settings.reminders.permission.denied", action: "settings.reminders.permission.open")
        case .allowed, .unknown:
            if !model.notificationsOn {
                card("settings.notifications.off", action: "settings.reminders.permission.allow")
            }
        }
    }

    private func card(_ text: LocalizedStringKey, action: LocalizedStringKey) -> some View {
        Section {
            VStack(alignment: .leading, spacing: FadioSpacing.s) {
                HStack(alignment: .top, spacing: FadioSpacing.s) {
                    FadioIconBadge(systemName: "bell.slash", color: .fadioAmber)
                    Text(text)
                        .font(.subheadline)
                        .foregroundStyle(Color.fadioInk)
                }
                Button { model.turnNotifications(true, app: app) } label: { Text(action) }
                    .buttonStyle(.fadioPrimary)
            }
            .padding(.vertical, FadioSpacing.xxs)
        }
        .listRowBackground(Color.fadioSurface)
    }
}

/// Relit l'autorisation d'iOS à l'ouverture, et de retour des réglages de l'iPhone où elle a pu changer.
private struct NotificationPermissionRefresh: ViewModifier {
    @Environment(\.scenePhase) private var scenePhase

    func body(content: Content) -> some View {
        content
            .task { await ReminderCenter.shared.refreshPermission() }
            .onChange(of: scenePhase) { _, phase in
                if phase == .active { Task { await ReminderCenter.shared.refreshPermission() } }
            }
    }
}

private struct ReminderKindToggle: View {
    let model: DeviceProfileModel
    let kind: ReminderKind
    @Environment(AppModel.self) private var app

    var body: some View {
        Toggle(isOn: Binding(get: { model.reminders.isOn(kind) }, set: { value in model.change(app) { $0.set(kind, on: value) } })) {
            SettingsRowLabel(SettingsDeviceText.reminder(kind), symbol: SettingsDeviceText.reminderSymbol(kind),
                             color: SettingsDeviceText.reminderColor(kind))
        }
    }
}

private extension DeviceProfileModel {
    func change(_ app: AppModel, _ edit: (inout ReminderSettings) -> Void) {
        var reminders = self.reminders
        edit(&reminders)
        update(reminders: reminders)
        ReminderCenter.shared.schedule(model: app)
        RemotePushCenter.shared.refresh(model: app)
    }

    /// Allume ou coupe tout. Allumer demande aussi l'accord d'iOS, ou ouvre ses réglages s'il a été refusé.
    func turnNotifications(_ isOn: Bool, app: AppModel) {
        update(notificationsOn: isOn)
        if isOn {
            ReminderCenter.shared.schedule(model: app)
        } else {
            ReminderCenter.shared.clear()
        }
        RemotePushCenter.shared.refresh(model: app)
        WorkoutCenter.shared.refreshActivity()
        FastingCenter.shared.notificationsChanged()
        guard isOn else { return }
        switch ReminderCenter.shared.permission {
        case .notAsked:
            Task {
                await ReminderCenter.shared.askPermission(model: app)
                // Un repos en cours a été programmé avant l'accord : on le reprogramme.
                WorkoutCenter.shared.refreshActivity()
            }
        case .denied:
            if let url = URL(string: UIApplication.openNotificationSettingsURLString) { UIApplication.shared.open(url) }
        case .allowed, .unknown:
            break
        }
    }
}

// MARK: Rappels

struct RemindersView: View {
    let model: DeviceProfileModel
    @Environment(AppModel.self) private var app

    var body: some View {
        Form {
            NotificationStatusSection(model: model)
            Section {
                ForEach(ReminderKind.local, id: \.self) { kind in
                    ReminderKindToggle(model: model, kind: kind)
                    if model.reminders.isOn(kind) {
                        ForEach(ReminderSlot.allCases.filter { $0.kind == kind }, id: \.self) { slot in
                            DatePicker(SettingsDeviceText.slot(slot), selection: timeBinding(slot), displayedComponents: .hourAndMinute)
                                .font(.subheadline)
                                .foregroundStyle(Color.fadioInk2)
                                .frame(minHeight: 44)
                        }
                        if kind == .workout { workoutDays }
                    }
                }
            } header: {
                Text("settings.reminders.section")
            } footer: {
                VStack(alignment: .leading, spacing: FadioSpacing.xs) {
                    Text("settings.reminders.footer")
                    YouOnDeviceNote()
                }
            }
            .listRowBackground(Color.fadioSurface)
            Section {
                Toggle("settings.reminders.quietHours", isOn: Binding(
                    get: { model.reminders.quietHours },
                    set: { value in change { $0.quietHours = value } }
                ))
                .frame(minHeight: 44)
            } footer: {
                Text("settings.reminders.quietHours.footer")
            }
            .listRowBackground(Color.fadioSurface)
        }
        .settingsFormStyle()
        .navigationTitle(Text("settings.reminders.title"))
        .navigationBarTitleDisplayMode(.inline)
        .animation(.default, value: model.reminders.enabled)
        .modifier(NotificationPermissionRefresh())
    }

    // MARK: Lignes

    private var workoutDays: some View {
        HStack(spacing: FadioSpacing.xxs) {
            ForEach(1...7, id: \.self) { day in
                let isOn = model.reminders.workoutDays.contains(day)
                Button {
                    Haptics.selection()
                    change { $0.toggleWorkoutDay(day) }
                } label: {
                    Text(verbatim: SettingsDeviceText.weekdayLetter(day))
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(isOn ? Color.white : Color.fadioInk2)
                        .frame(width: 34, height: 34)
                        .background(isOn ? Color.fadioViolet : Color.fadioSurface2, in: Circle())
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text(verbatim: SettingsDeviceText.weekdayName(day)))
                .accessibilityAddTraits(isOn ? .isSelected : [])
            }
        }
    }

    private func timeBinding(_ slot: ReminderSlot) -> Binding<Date> {
        let calendar = Calendar.current
        return Binding(
            get: {
                let minutes = model.reminders.minutes(for: slot)
                return calendar.date(bySettingHour: minutes / 60, minute: minutes % 60, second: 0, of: .now) ?? .now
            },
            set: { date in
                let parts = calendar.dateComponents([.hour, .minute], from: date)
                change { $0.set(slot, minutes: (parts.hour ?? 0) * 60 + (parts.minute ?? 0)) }
            }
        )
    }

    private func change(_ edit: (inout ReminderSettings) -> Void) { model.change(app, edit) }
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
            context.dayText(context.startOfDay(status.nextPeriod), dayStyle)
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
    @Environment(AppModel.self) private var app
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
        // Pas de rappels pendant les vacances.
        .onChange(of: model.vacation) { ReminderCenter.shared.schedule(model: app) }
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
        case .evening: return "settings.reminders.evening"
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
        case .evening: return "moon.stars.fill"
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
        case .evening: return .fadioSky
        case .reports: return .fadioViolet
        case .friends: return .fadioAmber
        }
    }

    static func slot(_ slot: ReminderSlot) -> LocalizedStringKey {
        switch slot {
        case .lunch: return "settings.reminders.time.lunch"
        case .dinner: return "settings.reminders.time.dinner"
        case .water, .workout, .weighIn, .evening: return "settings.reminders.time"
        }
    }

    /// `day` : 1 = lundi … 7 = dimanche.
    static func weekdayLetter(_ day: Int) -> String { calendar.veryShortStandaloneWeekdaySymbols[day % 7].uppercased() }
    static func weekdayName(_ day: Int) -> String { calendar.standaloneWeekdaySymbols[day % 7] }

    /// Dans la langue de l'app, pas celle de la région de l'iPhone.
    private static var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.locale = Locale(identifier: Bundle.main.preferredLocalizations.first ?? "fr")
        return calendar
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
