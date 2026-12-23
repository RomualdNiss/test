import SwiftUI
import FadioFeatures

// Feuilles d'Aujourd'hui (eau, pesée, récupération, brouillon, qualité des données, bilans),
// dans le style des feuilles de détail : fond lavande, cartes, boutons FADIO. Règles : FadioFeatures/Today.

/// Le modèle d'Aujourd'hui pour une feuille : celui de la session, sinon un modèle neuf sur le même contexte.
private struct TodayModelResolver {
    let shared: TodayModel?
    let context: FadioContext

    @MainActor
    func resolve() -> TodayModel {
        shared ?? TodayModel(context: context, memory: TodayMemory(store: UserDefaultsTodayStore()))
    }
}

/// Barre d'outils commune : fermer.
private struct CloseToolbar: ToolbarContent {
    let dismiss: DismissAction

    var body: some ToolbarContent {
        ToolbarItem(placement: .cancellationAction) {
            Button("action.done") { dismiss() }
        }
    }
}

/// La colonne de cartes d'une feuille, sur le fond lavande.
private struct SheetColumn<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: FadioSpacing.s) { content }
                .padding(.horizontal, FadioSpacing.m)
                .padding(.top, FadioSpacing.xs)
                .padding(.bottom, FadioSpacing.xxl)
        }
        .background(.fadioBackground)
        .scrollDismissesKeyboard(.interactively)
    }
}

/// Titre d'une carte.
private struct CardTitle: View {
    let key: LocalizedStringKey

    init(_ key: LocalizedStringKey) {
        self.key = key
    }

    var body: some View {
        Text(key)
            .font(.headline)
            .foregroundStyle(.fadioInk)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityAddTraits(.isHeader)
    }
}

/// Un surtitre en capitales (au-dessus d'un chiffre).
private struct Eyebrow: View {
    let key: LocalizedStringKey

    init(_ key: LocalizedStringKey) {
        self.key = key
    }

    var body: some View {
        Text(key)
            .font(.caption.weight(.bold))
            .textCase(.uppercase)
            .foregroundStyle(.fadioInk2)
    }
}

/// Une erreur d'écriture, en corail lisible.
private struct SheetError: View {
    let message: String

    var body: some View {
        Label {
            Text(verbatim: message)
                .fixedSize(horizontal: false, vertical: true)
        } icon: {
            Image(systemName: "exclamationmark.triangle.fill")
        }
        .font(.footnote.weight(.semibold))
        .foregroundStyle(.fadioCoralText)
    }
}

/// Une note de bas de feuille.
private struct SheetFootnote: View {
    let key: LocalizedStringKey

    init(_ key: LocalizedStringKey) {
        self.key = key
    }

    var body: some View {
        Text(key)
            .font(.footnote)
            .foregroundStyle(.fadioInk3)
            .fixedSize(horizontal: false, vertical: true)
    }
}

// MARK: - Eau

/// L'eau du jour : le verre se remplit, on choisit un récipient (ou on ajuste la quantité), un seul bouton ajoute.
struct WaterSheet: View {
    let day: DayKey
    @Environment(FadioBarModel.self) private var bar: FadioBarModel?
    @Environment(TodayModel.self) private var shared: TodayModel?
    @Environment(\.fadioContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize
    @ScaledMetric(relativeTo: .largeTitle) private var glassHeight = 150
    @ScaledMetric(relativeTo: .title2) private var amountWidth = 84
    /// La quantité à ajouter, en millilitres, telle que saisie.
    @State private var amount = "250"
    @State private var goalModel: HydrationGoalModel?
    /// Le nouvel objectif en cours de réglage (nil : inchangé).
    @State private var goalDraft: Double?
    @State private var added: Double = 0
    @FocusState private var amountFocused: Bool

    private var liters: Double? { WaterPresets.liters(fromMilliliters: amount) }

    var body: some View {
        let today = TodayModelResolver(shared: shared, context: context).resolve()
        let progress = WaterProgress(liters: today.day == day ? today.waterLiters : added, goal: goal(today))
        NavigationStack {
            SheetColumn {
                hero(progress)
                addCard(today)
                goalCard(progress.goal)
                if let error = today.writeError ?? goalModel?.writeError {
                    SheetError(message: error.userMessage)
                }
                SheetFootnote("today.water.footer")
            }
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle(Text("home.water.title"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { CloseToolbar(dismiss: dismiss) }
            .sensoryFeedback(.increase, trigger: added)
            .sensoryFeedback(.success, trigger: progress.reached) { before, after in !before && after && added > 0 }
            .task {
                let model = HydrationGoalModel(context: context)
                goalModel = model
                await model.load()
            }
        }
        .presentationDragIndicator(.visible)
    }

    /// Le verre qui se remplit (avec l'aperçu de l'ajout), la quantité bue et l'objectif.
    private func hero(_ progress: WaterProgress) -> some View {
        FadioCard(style: .tinted(.fadioSky), padding: FadioSpacing.l) {
            VStack(spacing: FadioSpacing.s) {
                TodayWaterGlass(progress: progress.fraction, preview: progress.fraction(adding: liters ?? 0))
                    .frame(height: min(glassHeight, 200))
                VStack(spacing: FadioSpacing.xxs) {
                    Text(verbatim: Format.liters(progress.liters))
                        .font(.largeTitle.weight(.heavy).monospacedDigit())
                        .foregroundStyle(.fadioInk)
                        .contentTransition(.numericText(value: progress.liters))
                        .animation(FadioMotion.snappy, value: progress.liters)
                        .minimumScaleFactor(0.6)
                        .lineLimit(1)
                    if let goal = progress.goal {
                        Text(verbatim: String(localized: "today.water.of \(Format.liters(goal))"))
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.fadioInk2)
                    }
                    if progress.reached {
                        Label("today.water.reached", systemImage: "checkmark.circle.fill")
                            .font(.subheadline.weight(.bold))
                            .foregroundStyle(.fadioSuccessText)
                    } else if let remaining = progress.remaining {
                        Text(verbatim: String(localized: "today.now.water.remaining \(Format.liters(remaining))"))
                            .font(.footnote)
                            .foregroundStyle(.fadioInk2)
                            .multilineTextAlignment(.center)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            .frame(maxWidth: .infinity)
        }
        .accessibilityElement(children: .combine)
    }

    private func addCard(_ today: TodayModel) -> some View {
        FadioCard(spacing: FadioSpacing.m) {
            CardTitle("today.water.what")
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: FadioSpacing.xs), count: typeSize.isAccessibilitySize ? 2 : 4),
                      spacing: FadioSpacing.xs) {
                ForEach(WaterVessel.allCases, id: \.self) { vesselTile($0) }
            }
            HStack(spacing: FadioSpacing.s) {
                stepButton("minus", label: "today.water.less") { step(up: false) }
                HStack(alignment: .firstTextBaseline, spacing: FadioSpacing.xxs) {
                    TextField("today.water.custom.placeholder", text: $amount)
                        .keyboardType(.numberPad)
                        .focused($amountFocused)
                        .multilineTextAlignment(.trailing)
                        .font(.title2.weight(.heavy).monospacedDigit())
                        .foregroundStyle(.fadioInk)
                        .frame(width: amountWidth)
                    Text("today.water.custom.unit")
                        .font(.headline)
                        .foregroundStyle(.fadioInk2)
                        .accessibilityHidden(true)
                }
                .frame(maxWidth: .infinity, minHeight: 44)
                .contentShape(Rectangle())
                .onTapGesture { amountFocused = true }
                stepButton("plus", label: "today.water.more") { step(up: true) }
            }
            Button { add(today) } label: {
                if let liters {
                    Text("today.water.add \(Format.milliliters(liters * 1000))")
                } else {
                    Text("today.water.custom.add")
                }
            }
            .buttonStyle(.fadioPrimary)
            .disabled(liters == nil)
            .accessibilityIdentifier("water.add")
            if today.day == day, today.waterLiters > 0, today.summary.value != nil {
                Button { remove(today) } label: {
                    if let liters {
                        Text("today.water.remove \(Format.milliliters(min(liters, today.waterLiters) * 1000))")
                    } else {
                        Text("today.water.remove.custom")
                    }
                }
                .buttonStyle(.fadioSecondaryWide)
                .disabled(liters == nil)
                .accessibilityIdentifier("water.remove")
            }
        }
    }

    private func vesselTile(_ vessel: WaterVessel) -> some View {
        let isSelected = liters == Double(vessel.milliliters) / 1000
        return Button {
            Haptics.selection()
            amountFocused = false
            amount = String(vessel.milliliters)
        } label: {
            VStack(spacing: FadioSpacing.xxs) {
                WaterVesselIcon(vessel: vessel)
                    .padding(.bottom, FadioSpacing.xxs)
                Text(Self.name(vessel))
                    .font(.footnote.weight(.bold))
                    .foregroundStyle(.fadioInk)
                Text(verbatim: vessel.milliliters < 1000 ? Format.milliliters(Double(vessel.milliliters)) : Format.liters(1))
                    .font(.caption.weight(.semibold).monospacedDigit())
                    .foregroundStyle(.fadioInk2)
            }
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .padding(.vertical, FadioSpacing.s)
            .padding(.horizontal, FadioSpacing.xxs)
            .frame(maxWidth: .infinity)
            .background(isSelected ? Color.fadioSky.opacity(0.16) : Color.fadioSurface2,
                        in: RoundedRectangle(cornerRadius: FadioRadius.control, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: FadioRadius.control, style: .continuous)
                    .strokeBorder(Color.fadioSky, lineWidth: isSelected ? 2 : 0)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
    }

    private func goalCard(_ current: Double?) -> some View {
        let shown = goalDraft ?? current ?? 2
        return FadioCard {
            CardTitle("today.water.goal.edit")
            HStack(spacing: FadioSpacing.s) {
                stepButton("minus", label: "today.water.goal.less") { goalDraft = WaterPresets.steppedGoal(liters: shown, up: false) }
                Text(verbatim: Format.liters(shown))
                    .font(.title2.weight(.heavy).monospacedDigit())
                    .foregroundStyle(.fadioInk)
                    .frame(maxWidth: .infinity)
                stepButton("plus", label: "today.water.goal.more") { goalDraft = WaterPresets.steppedGoal(liters: shown, up: true) }
            }
            if shown != current {
                Button("today.water.goal.save") {
                    Task {
                        await goalModel?.set(liters: shown)
                        if goalModel?.writeError == nil { goalDraft = nil }
                    }
                }
                .buttonStyle(.fadioSecondaryWide)
                .disabled(goalModel == nil)
            }
        }
    }

    private func stepButton(_ symbol: String, label: LocalizedStringKey, action: @escaping () -> Void) -> some View {
        Button {
            Haptics.selection()
            action()
        } label: {
            Image(systemName: symbol)
                .font(.headline.weight(.bold))
                .foregroundStyle(.fadioSkyText)
                .frame(width: 48, height: 48)
                .background(Color.fadioSky.opacity(0.14), in: Circle())
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(label))
    }

    private func step(up: Bool) {
        amountFocused = false
        amount = String(Int(WaterPresets.stepped(milliliters: (liters ?? 0) * 1000, up: up)))
    }

    private func add(_ today: TodayModel) {
        guard let liters else { return }
        amountFocused = false
        Task {
            if await today.logWater(liters: liters, on: day) { added += liters }
        }
    }

    private func remove(_ today: TodayModel) {
        guard let liters else { return }
        amountFocused = false
        Haptics.tap()
        Task {
            // Un verre encore annulable part d'abord : le nouveau total doit arriver après lui.
            await bar?.commitNow()
            await today.removeWater(liters: liters)
        }
    }

    private static func name(_ vessel: WaterVessel) -> LocalizedStringKey {
        switch vessel {
        case .cup: return "today.water.vessel.cup"
        case .glass: return "today.water.vessel.glass"
        case .flask: return "today.water.vessel.flask"
        case .bottle: return "today.water.vessel.bottle"
        }
    }

    /// L'objectif enregistré, sinon celui du jour affiché.
    private func goal(_ today: TodayModel) -> Double? {
        if let stored = goalModel?.goal.value ?? nil { return stored }
        return today.day == day ? today.hydrationGoal : nil
    }
}

// MARK: - Pesée

struct WeightSheet: View {
    let day: DayKey
    @Environment(TodayModel.self) private var shared: TodayModel?
    @Environment(TodayHistoryModel.self) private var history: TodayHistoryModel?
    @Environment(\.fadioContext) private var context
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @ScaledMetric(relativeTo: .largeTitle) private var numberSize = 56
    @State private var text = ""
    @FocusState private var focused: Bool

    var body: some View {
        let today = TodayModelResolver(shared: shared, context: context).resolve()
        let entered = WeightInput.kilograms(from: text)
        NavigationStack {
            SheetColumn {
                FadioCard(padding: FadioSpacing.l) {
                    HStack(alignment: .firstTextBaseline, spacing: FadioSpacing.xs) {
                        TextField("today.weight.placeholder", text: $text)
                            .keyboardType(.decimalPad)
                            .font(.system(size: numberSize, weight: .heavy, design: .rounded).monospacedDigit())
                            .foregroundStyle(.fadioInk)
                            .multilineTextAlignment(.center)
                            .focused($focused)
                        Text("today.weight.unit")
                            .font(.title2.weight(.bold))
                            .foregroundStyle(.fadioInk2)
                    }
                    .frame(maxWidth: .infinity, minHeight: 72)
                    if let last = lastWeight {
                        Text(verbatim: String(localized: "today.weight.last \(Format.kg(last))"))
                            .font(.subheadline)
                            .foregroundStyle(.fadioInk2)
                            .frame(maxWidth: .infinity)
                            .multilineTextAlignment(.center)
                        if let kg = entered, abs(kg - last) >= 0.05 {
                            Text(verbatim: String(localized: "today.weight.delta \(TodayText.signedKg(kg - last))"))
                                .font(.subheadline.weight(.bold).monospacedDigit())
                                .foregroundStyle(.fadioVioletText)
                                .frame(maxWidth: .infinity)
                                .multilineTextAlignment(.center)
                        }
                    }
                }

                if let history, day == history.endDay {
                    WeightTrendStrip(history: history, todayWeight: today.day == day ? (entered ?? today.weightKg) : entered)
                }

                if !text.isEmpty, entered == nil {
                    SheetError(message: String(localized: "today.weight.invalid"))
                }
                if let error = today.writeError {
                    SheetError(message: error.userMessage)
                }

                Button {
                    save(today)
                } label: {
                    Label("today.weight.save", systemImage: "checkmark")
                }
                .buttonStyle(.fadioPrimary)
                .disabled(entered == nil)
            }
            .navigationTitle(Text(verbatim: TodayText.dayTitle(day, context: context)))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("action.cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("today.weight.save") { save(today) }
                        .disabled(entered == nil)
                }
            }
            .onAppear {
                if let current = (today.day == day ? today.weightKg : nil) {
                    text = current.formatted(.number.precision(.fractionLength(0...2)).grouping(.never))
                }
                focused = true
            }
        }
        .presentationDragIndicator(.visible)
    }

    private func save(_ today: TodayModel) {
        guard let kg = WeightInput.kilograms(from: text) else { return }
        Task {
            if await today.logWeight(kg: kg, on: day) { dismiss() }
        }
    }

    private var lastWeight: Double? {
        // Un poids de profil à 0 n'est pas un poids : pas de « Dernier poids connu : 0 kg ».
        MeasuredValues.present(app.profile?.currentWeightKg)
    }
}

/// La tendance de la semaine sous la pesée : pente et petite courbe.
private struct WeightTrendStrip: View {
    let history: TodayHistoryModel
    let todayWeight: Double?

    var body: some View {
        let points = history.lastWeekWeights(todayWeight: todayWeight)
        let trend = history.weightTrend(todayWeight: todayWeight)
        if points.count > 1 || trend != nil {
            FadioCard {
                HStack(alignment: .center, spacing: FadioSpacing.s) {
                    FadioIconBadge(systemName: "chart.line.uptrend.xyaxis", color: .fadioViolet, size: 32)
                    VStack(alignment: .leading, spacing: 2) {
                        Eyebrow("today.weight.trend")
                        if let trend {
                            Text(verbatim: String(localized: "today.weight.week \(TodayText.signedKg(trend.slopePerWeek))"))
                                .font(.subheadline.weight(.heavy).monospacedDigit())
                                .foregroundStyle(.fadioInk)
                        }
                    }
                    Spacer(minLength: FadioSpacing.xs)
                    if points.count > 1 {
                        TodaySparkline(values: points.map(\.kg), color: .fadioViolet)
                            .frame(width: 88, height: 32)
                    }
                }
                .accessibilityElement(children: .combine)
            }
        }
    }
}

// MARK: - Récupération

struct RecoverySheet: View {
    let day: DayKey
    @Environment(TodayModel.self) private var shared: TodayModel?
    @Environment(\.fadioContext) private var context
    @Environment(\.dismiss) private var dismiss
    @State private var values = RecoveryValues()
    @State private var didPrefill = false

    var body: some View {
        let today = TodayModelResolver(shared: shared, context: context).resolve()
        NavigationStack {
            SheetColumn {
                ReadinessCard(values: values)

                FadioSectionHeader("today.recovery.section.sleep")
                FadioCard {
                    OptionalStepper(title: "today.recovery.sleep", symbol: "moon.fill", color: .fadioViolet,
                                    value: $values.sleepHours, range: 0...16, step: 0.5, defaultValue: 7.5) {
                        TodayText.hours($0)
                    }
                    Divider()
                    ScaleRow(title: "today.recovery.sleepQuality", value: $values.sleepQuality)
                }

                FadioSectionHeader("today.recovery.section.body")
                FadioCard {
                    ScaleRow(title: "today.recovery.soreness", value: $values.soreness)
                    Divider()
                    ScaleRow(title: "today.recovery.mood", value: $values.mood)
                    Divider()
                    Toggle(isOn: Binding(get: { values.restDay ?? false }, set: { values.restDay = $0 })) {
                        Text("today.recovery.restDay")
                            .font(.subheadline.weight(.bold))
                            .foregroundStyle(.fadioInk)
                    }
                    .tint(.fadioViolet)
                    .frame(minHeight: 44)
                }

                FadioSectionHeader("today.recovery.section.heart")
                FadioCard {
                    OptionalStepper(title: "today.recovery.restingHr", symbol: "heart.fill", color: .fadioCoral,
                                    value: $values.restingHr, range: 30...120, step: 1, defaultValue: 60) {
                        String(localized: "today.recovery.bpm \(Format.whole($0))")
                    }
                    Divider()
                    OptionalStepper(title: "today.recovery.hrv", symbol: "waveform.path.ecg", color: .fadioViolet,
                                    value: $values.hrv, range: 5...200, step: 1, defaultValue: 50) {
                        String(localized: "today.recovery.ms \(Format.whole($0))")
                    }
                }

                if let error = today.writeError {
                    SheetError(message: error.userMessage)
                }
                Button {
                    save(today)
                } label: {
                    Label("today.recovery.save", systemImage: "checkmark")
                }
                .buttonStyle(.fadioPrimary)
                .disabled(values.isEmpty || !values.isValid)
                SheetFootnote("today.recovery.footer")
            }
            .navigationTitle(Text("today.recovery.title"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("action.cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("today.recovery.save") { save(today) }
                        .disabled(values.isEmpty || !values.isValid)
                }
            }
            .onAppear {
                guard !didPrefill else { return }
                didPrefill = true
                if today.day == day { values = RecoveryValues(entry: today.entry) }
            }
        }
        .presentationDragIndicator(.visible)
    }

    private func save(_ today: TodayModel) {
        Task { if await today.logRecovery(values, on: day) { dismiss() } }
    }
}

/// La forme estimée : demi-jauge, score sur 100 écrit au centre, conseil à côté.
private struct ReadinessCard: View {
    let values: RecoveryValues
    @Environment(\.dynamicTypeSize) private var typeSize
    @ScaledMetric(relativeTo: .largeTitle) private var gaugeWidth = 148

    var body: some View {
        let level = RecoveryReadiness.level(values)
        let score = RecoveryReadiness.score(values) ?? 0
        let points = RecoveryReadiness.points(values) ?? 0
        FadioCard(style: .tinted(tint(level))) {
            Eyebrow("today.recovery.readiness")
            if let level {
                let layout = typeSize.isAccessibilitySize
                    ? AnyLayout(VStackLayout(alignment: .leading, spacing: FadioSpacing.s))
                    : AnyLayout(HStackLayout(alignment: .center, spacing: FadioSpacing.l))
                layout {
                    ZStack(alignment: .bottom) {
                        FadioSemiGauge(progress: score, color: tint(level), lineWidth: 12)
                        VStack(spacing: 0) {
                            Text(verbatim: "\(points)")
                                .font(.title.weight(.heavy).monospacedDigit())
                                .foregroundStyle(.fadioInk)
                                .minimumScaleFactor(0.6)
                                .lineLimit(1)
                            Text("today.recovery.readiness.of")
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(.fadioInk2)
                        }
                    }
                    .frame(width: min(gaugeWidth, 220))
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(Text("today.recovery.readiness"))
                    .accessibilityValue(Text("today.recovery.readiness.a11y \(points)"))
                    VStack(alignment: .leading, spacing: FadioSpacing.xxs) {
                        Text(levelTitle(level))
                            .font(.headline)
                            .foregroundStyle(textTint(level))
                            .fixedSize(horizontal: false, vertical: true)
                        Text(levelAdvice(level))
                            .font(.subheadline)
                            .foregroundStyle(.fadioInk2)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .accessibilityElement(children: .combine)
                }
            } else {
                Text("today.recovery.readiness.empty")
                    .font(.subheadline)
                    .foregroundStyle(.fadioInk2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Text("today.recovery.readiness.footer")
                .font(.caption)
                .foregroundStyle(.fadioInk3)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func tint(_ level: RecoveryReadiness?) -> Color {
        guard let level else { return .fadioViolet }
        switch level {
        case .good: return .fadioSuccess
        case .low: return .fadioCoral
        case .fair: return .fadioViolet
        }
    }

    private func textTint(_ level: RecoveryReadiness) -> Color {
        switch level {
        case .good: return .fadioSuccessText
        case .low: return .fadioCoralText
        case .fair: return .fadioVioletText
        }
    }

    private func levelTitle(_ level: RecoveryReadiness) -> LocalizedStringKey {
        switch level {
        case .good: return "today.recovery.readiness.good"
        case .fair: return "today.recovery.readiness.fair"
        case .low: return "today.recovery.readiness.low"
        }
    }

    private func levelAdvice(_ level: RecoveryReadiness) -> LocalizedStringKey {
        switch level {
        case .good: return "today.recovery.readiness.good.detail"
        case .fair: return "today.recovery.readiness.fair.detail"
        case .low: return "today.recovery.readiness.low.detail"
        }
    }
}

/// Un nombre facultatif : « Ajouter », puis un pas à pas avec la valeur en gros.
private struct OptionalStepper: View {
    let title: LocalizedStringKey
    let symbol: String
    let color: Color
    @Binding var value: Double?
    let range: ClosedRange<Double>
    let step: Double
    let defaultValue: Double
    let format: (Double) -> String

    var body: some View {
        HStack(spacing: FadioSpacing.s) {
            FadioIconBadge(systemName: symbol, color: color, size: 32)
            if let current = value {
                Stepper(value: Binding(get: { current }, set: { value = $0 }), in: range, step: step) {
                    VStack(alignment: .leading, spacing: 0) {
                        Text(title)
                            .font(.subheadline.weight(.bold))
                            .foregroundStyle(.fadioInk)
                            .fixedSize(horizontal: false, vertical: true)
                        Text(verbatim: format(current))
                            .font(.title3.weight(.heavy).monospacedDigit())
                            .foregroundStyle(.fadioInk)
                    }
                }
                Button {
                    value = nil
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.title3)
                        .foregroundStyle(.fadioInk3)
                        .frame(minWidth: 44, minHeight: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text("today.recovery.clear"))
            } else {
                Text(title)
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(.fadioInk)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: FadioSpacing.xs)
                Button {
                    Haptics.selection()
                    value = defaultValue
                } label: {
                    Label("today.recovery.add", systemImage: "plus")
                }
                .buttonStyle(.fadioSecondary)
            }
        }
        .frame(minHeight: 44)
    }
}

/// Une échelle de 1 à 5 : cinq pastilles, toucher la pastille choisie l'efface.
private struct ScaleRow: View {
    let title: LocalizedStringKey
    @Binding var value: Double?

    var body: some View {
        VStack(alignment: .leading, spacing: FadioSpacing.xs) {
            Text(title)
                .font(.subheadline.weight(.bold))
                .foregroundStyle(.fadioInk)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: FadioSpacing.xs) {
                ForEach(1...5, id: \.self) { level in
                    levelButton(level)
                }
            }
        }
        .accessibilityElement(children: .contain)
    }

    private func levelButton(_ level: Int) -> some View {
        let selected = value.map { Int($0) } == level
        let shape = RoundedRectangle(cornerRadius: FadioRadius.control, style: .continuous)
        return Button {
            Haptics.selection()
            value = selected ? nil : Double(level)
        } label: {
            Text(verbatim: "\(level)")
                .font(.headline.monospacedDigit())
                .foregroundStyle(selected ? Color.fadioVioletText : Color.fadioInk)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .frame(maxWidth: .infinity, minHeight: 44)
                .background(selected ? Color.fadioViolet.opacity(0.18) : Color.fadioSurface2, in: shape)
                .overlay(shape.strokeBorder(selected ? Color.fadioViolet : Color.clear, lineWidth: 2))
                .contentShape(shape)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text("today.recovery.scale.a11y \(level)"))
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

// MARK: - Brouillon ChatGPT

struct DraftSheet: View {
    let id: String
    @Environment(\.fadioContext) private var context
    @Environment(AppModel.self) private var app
    @Environment(TodayModel.self) private var shared: TodayModel?
    @Environment(\.dismiss) private var dismiss
    @State private var model: DraftModel?

    var body: some View {
        NavigationStack {
            Group {
                if let model {
                    DraftContent(model: model)
                } else {
                    LoadingStateView()
                }
            }
            .background(.fadioBackground)
            .navigationTitle(Text("today.draft.title"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { CloseToolbar(dismiss: dismiss) }
            .task {
                let memory = shared?.memory ?? TodayMemory(store: UserDefaultsTodayStore())
                let created = DraftModel(id: id, context: context, memory: memory, userId: app.profile?.id)
                model = created
                await created.load()
            }
        }
        .presentationDragIndicator(.visible)
    }
}

private struct DraftContent: View {
    let model: DraftModel

    var body: some View {
        if model.draft.value == nil, let error = model.draft.error {
            ErrorStateView(message: error.kind == .notFound ? String(localized: "today.draft.gone") : error.userMessage) {
                await model.load()
            }
        } else if let preview = model.preview, let draft = model.draft.value {
            let isRoutine = draft.kindValue == .routine
            SheetColumn {
                FadioCard(style: .tinted(.fadioViolet)) {
                    HStack(alignment: .top, spacing: FadioSpacing.s) {
                        FadioIconBadge(systemName: kindSymbol(isRoutine: isRoutine), color: .fadioViolet, size: 44)
                        VStack(alignment: .leading, spacing: FadioSpacing.xxs) {
                            Text(isRoutine ? LocalizedStringKey("today.draft.kind.routine") : LocalizedStringKey("today.draft.kind.workout"))
                                .font(.caption.weight(.bold))
                                .textCase(.uppercase)
                                .foregroundStyle(.fadioInk2)
                                .accessibilityLabel(Text("today.draft.kind"))
                                .accessibilityValue(Text(isRoutine ? LocalizedStringKey("today.draft.kind.routine") : LocalizedStringKey("today.draft.kind.workout")))
                            Text(verbatim: preview.title ?? String(localized: "today.draft.untitled"))
                                .font(.title3.weight(.heavy))
                                .foregroundStyle(.fadioInk)
                                .fixedSize(horizontal: false, vertical: true)
                                .accessibilityAddTraits(.isHeader)
                            if let expires = draft.expiresAt.flatMap(CelebrationDates.parse) {
                                HStack(spacing: FadioSpacing.xxs) {
                                    Text("today.draft.expires")
                                    Text(expires, style: .relative)
                                }
                                .font(.footnote)
                                .foregroundStyle(.fadioInk2)
                                .accessibilityElement(children: .combine)
                            }
                        }
                    }
                    Text("today.draft.footer")
                        .font(.footnote)
                        .foregroundStyle(.fadioInk2)
                        .fixedSize(horizontal: false, vertical: true)
                }

                if !preview.lines.isEmpty {
                    FadioSectionHeader("today.draft.content")
                    FadioCard {
                        ForEach(Array(preview.lines.enumerated()), id: \.offset) { pair in
                            HStack(alignment: .firstTextBaseline, spacing: FadioSpacing.xs) {
                                Circle()
                                    .fill(Color.fadioViolet)
                                    .frame(width: 6, height: 6)
                                    .accessibilityHidden(true)
                                Text(verbatim: pair.element)
                                    .font(.subheadline)
                                    .foregroundStyle(.fadioInk)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    }
                }

                decision
            }
        } else {
            LoadingStateView()
        }
    }

    @ViewBuilder
    private var decision: some View {
        if model.belongsToAnotherAccount {
            SheetError(message: String(localized: "today.draft.otherAccount"))
        } else if let outcome = model.outcome {
            FadioCard(style: .tinted(outcome == .approved ? Color.fadioSuccess : Color.fadioInk3)) {
                Label(outcome == .approved ? LocalizedStringKey("today.draft.approved") : LocalizedStringKey("today.draft.declined"),
                      systemImage: outcomeSymbol(outcome))
                    .font(.headline)
                    .foregroundStyle(outcome == .approved ? Color.fadioSuccessText : Color.fadioInk2)
            }
        } else if model.canDecide {
            Button {
                Task { await model.decide(approve: true) }
            } label: {
                if model.isSending {
                    ProgressView().tint(.white)
                } else {
                    Label("today.draft.approve", systemImage: "checkmark")
                }
            }
            .buttonStyle(.fadioPrimary)
            .disabled(model.isSending)
            Button {
                Task { await model.decide(approve: false) }
            } label: {
                Text("today.draft.decline")
            }
            .buttonStyle(FadioSecondaryButtonStyle(color: .fadioCoral, textColor: .fadioCoralText, expands: true))
            .disabled(model.isSending)
        } else {
            Text("today.draft.closed")
                .font(.subheadline)
                .foregroundStyle(.fadioInk2)
                .fixedSize(horizontal: false, vertical: true)
        }
        if let error = model.error {
            SheetError(message: error.userMessage)
        }
    }

    private func outcomeSymbol(_ outcome: DraftModel.Outcome) -> String {
        outcome == .approved ? "checkmark.circle.fill" : "xmark.circle"
    }

    private func kindSymbol(isRoutine: Bool) -> String {
        isRoutine ? "list.bullet.rectangle" : "dumbbell.fill"
    }
}

// MARK: - Qualité des données

struct DataQualitySheet: View {
    @Environment(\.fadioContext) private var context
    @Environment(\.dismiss) private var dismiss
    @State private var model: DataQualityModel?

    var body: some View {
        NavigationStack {
            Group {
                if let model {
                    DataQualityContent(model: model)
                } else {
                    LoadingStateView()
                }
            }
            .background(.fadioBackground)
            .navigationTitle(Text("today.quality.title"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { CloseToolbar(dismiss: dismiss) }
            .task {
                let created = DataQualityModel(context: context)
                model = created
                await created.load()
            }
        }
        .presentationDragIndicator(.visible)
    }
}

private struct DataQualityContent: View {
    let model: DataQualityModel
    @Environment(\.fadioContext) private var context

    var body: some View {
        if model.issues.value == nil, let error = model.issues.error {
            ErrorStateView(message: error.userMessage) { await model.load() }
        } else if let issues = model.issues.value {
            SheetColumn {
                if model.issues.isStale {
                    StaleNotice()
                }
                if issues.isEmpty {
                    SheetEmptyState(pose: .thumbs, title: "today.quality.empty", detail: "today.quality.empty.detail")
                }
                ForEach(issues) { issue in
                    DataQualityIssueCard(issue: issue, model: model)
                }
                if let error = model.writeError {
                    SheetError(message: error.userMessage)
                }
                Button {
                    Task { await model.refresh() }
                } label: {
                    HStack(spacing: FadioSpacing.xs) {
                        if model.isRefreshing {
                            ProgressView()
                        } else {
                            Image(systemName: "arrow.clockwise")
                                .accessibilityHidden(true)
                        }
                        Text("today.quality.refresh")
                    }
                }
                .buttonStyle(.fadioSecondaryWide)
                .disabled(model.isRefreshing)
                SheetFootnote("today.quality.footer")
            }
        } else {
            LoadingStateView()
        }
    }

}

/// Une incohérence que l'utilisateur peut corriger, dite concrètement : la mesure, sa valeur, son jour,
/// sa provenance et pourquoi elle étonne. Deux gestes : la corriger (la saisie de ce jour-là s'ouvre),
/// ou confirmer qu'elle est juste (elle n'est plus signalée). Rien ne se contente de masquer l'alerte.
private struct DataQualityIssueCard: View {
    let issue: DataQualityIssue
    let model: DataQualityModel
    @Environment(\.fadioContext) private var context
    @Environment(AppRouter.self) private var router

    private var day: DayKey? { issue.date.flatMap { DayKey(String($0.prefix(10))) } }

    var body: some View {
        FadioCard {
            HStack(alignment: .top, spacing: FadioSpacing.s) {
                FadioIconBadge(systemName: symbol, color: .fadioAmber, size: 36)
                VStack(alignment: .leading, spacing: FadioSpacing.xxs) {
                    Text(verbatim: title)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.fadioInk2)
                    if let value = formatted(issue.value) {
                        Text(verbatim: value)
                            .font(.title2.weight(.heavy).monospacedDigit())
                            .foregroundStyle(.fadioInk)
                    }
                    Text(verbatim: reason)
                        .font(.subheadline)
                        .foregroundStyle(.fadioInk)
                        .fixedSize(horizontal: false, vertical: true)
                    if let source = sourceText {
                        Text(verbatim: source)
                            .font(.caption)
                            .foregroundStyle(.fadioInk3)
                    }
                }
                Spacer(minLength: 0)
            }
            .accessibilityElement(children: .combine)
            ViewThatFits(in: .horizontal) {
                HStack(spacing: FadioSpacing.xs) { actions }
                VStack(alignment: .leading, spacing: FadioSpacing.xs) { actions }
            }
        }
    }

    @ViewBuilder
    private var actions: some View {
        if let route = correction {
            Button {
                router.present(route)
            } label: {
                Label("today.quality.fix", systemImage: "pencil")
            }
            .buttonStyle(.fadioSecondary)
        }
        Button("today.quality.confirm") { Task { await model.confirm(issue.id) } }
            .buttonStyle(FadioSecondaryButtonStyle(color: .fadioInk3, textColor: .fadioInk))
    }

    /// Où corriger : la saisie de la mesure, ce jour-là.
    private var correction: SheetRoute? {
        guard let day else { return nil }
        switch issue.field {
        case "weight": return .today(.weight(day: day))
        case "hydration", "water": return .today(.water(day: day))
        case "steps", "kcalIn": return .today(.energy(day: day))
        default: return nil
        }
    }

    private var dayText: String {
        guard let day else { return "" }
        return TodayText.format(day, context: context, .dateTime.weekday(.wide).day().month(.wide))
    }

    private var title: String {
        guard day != nil else { return issue.title ?? String(localized: "today.quality.issue") }
        switch issue.field {
        case "weight": return String(localized: "today.quality.weight.title \(dayText)")
        case "steps": return String(localized: "today.quality.steps.title \(dayText)")
        case "kcalIn": return String(localized: "today.quality.kcal.title \(dayText)")
        case "hydration", "water": return String(localized: "today.quality.hydration.title \(dayText)")
        default: return issue.title ?? String(localized: "today.quality.issue")
        }
    }

    private var symbol: String {
        switch issue.field {
        case "weight": return "scalemass.fill"
        case "steps": return "figure.walk"
        case "kcalIn": return "fork.knife"
        case "hydration", "water": return "drop.fill"
        default: return "exclamationmark.shield.fill"
        }
    }

    private func formatted(_ value: Double?) -> String? {
        guard let value else { return nil }
        switch issue.field {
        case "weight": return Format.kg(value)
        case "steps": return String(localized: "today.quality.steps.value \(Format.whole(value))")
        case "kcalIn": return String(localized: "today.quality.kcal.value \(Format.whole(value))")
        case "hydration", "water": return Format.liters(value)
        default: return nil
        }
    }

    /// Pourquoi la valeur étonne, avec la référence (pesée voisine, seuil d'une journée).
    private var reason: String {
        switch issue.field {
        case "weight":
            if let previous = formatted(issue.previousValue),
               let previousDay = issue.previousDate.flatMap({ DayKey(String($0.prefix(10))) }) {
                let when = TodayText.format(previousDay, context: context, .dateTime.day().month(.wide))
                return String(localized: "today.quality.weight.reason \(previous) \(when)")
            }
        case "steps", "kcalIn", "hydration", "water":
            if let threshold = formatted(issue.threshold) {
                return String(localized: "today.quality.threshold.reason \(threshold)")
            }
        default:
            break
        }
        return issue.message ?? String(localized: "today.quality.generic.reason")
    }

    private var sourceText: String? {
        switch issue.source {
        case "apple_health", "apple-health": return String(localized: "today.quality.source.health")
        case "manual", "journal": return String(localized: "today.quality.source.manual")
        case nil, "": return nil
        default: return String(localized: "today.quality.source.import")
        }
    }
}

/// Un état vide : la mascotte (96 pt au plus), un titre et une phrase.
private struct SheetEmptyState: View {
    let pose: MascotPose
    let title: LocalizedStringKey
    let detail: LocalizedStringKey

    var body: some View {
        FadioCard {
            VStack(spacing: FadioSpacing.s) {
                MascotView(pose: pose, size: 96)
                Text(title)
                    .font(.headline)
                    .foregroundStyle(.fadioInk)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                Text(detail)
                    .font(.subheadline)
                    .foregroundStyle(.fadioInk2)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity)
            .accessibilityElement(children: .combine)
        }
    }
}

// MARK: - Bilans

struct InsightSheet: View {
    let periodStart: DayKey?
    @Environment(\.fadioContext) private var context
    @Environment(TodayModel.self) private var shared: TodayModel?
    @Environment(AppRouter.self) private var router
    @Environment(\.dismiss) private var dismiss
    @State private var model: InsightsModel?

    var body: some View {
        NavigationStack {
            Group {
                if let model {
                    InsightsContent(model: model, openKeySettings: { router.present(.settings(.openAIKey)) })
                } else {
                    LoadingStateView()
                }
            }
            .background(.fadioBackground)
            .navigationTitle(Text("today.insight.title"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { CloseToolbar(dismiss: dismiss) }
            .task {
                let memory = shared?.memory ?? TodayMemory(store: UserDefaultsTodayStore())
                let created = InsightsModel(context: context, memory: memory, periodStart: periodStart)
                model = created
                await created.load()
            }
        }
        .presentationDragIndicator(.visible)
    }
}

private struct InsightsContent: View {
    let model: InsightsModel
    let openKeySettings: () -> Void
    @Environment(\.fadioContext) private var context

    var body: some View {
        if model.insights.value == nil, let error = model.insights.error {
            ErrorStateView(message: error.userMessage) { await model.load() }
        } else if let insights = model.insights.value {
            SheetColumn {
                if model.insights.isStale {
                    StaleNotice()
                }
                if insights.isEmpty {
                    SheetEmptyState(pose: .insights, title: "today.insight.empty", detail: "today.insight.empty.detail")
                }
                ForEach(insights) { insight in
                    VStack(alignment: .leading, spacing: FadioSpacing.xs) {
                        if let start = insight.periodStart {
                            Text(verbatim: periodLabel(start: start, end: insight.periodEnd, type: insight.periodType))
                                .font(.subheadline.weight(.bold))
                                .foregroundStyle(.fadioInk2)
                                .padding(.top, FadioSpacing.xs)
                                .accessibilityAddTraits(.isHeader)
                        }
                        FadioCard {
                            InsightBody(insight: insight)
                        }
                    }
                }
                FadioCard(style: .tinted(.fadioViolet)) {
                    generation
                }
                SheetFootnote("today.insight.footer")
            }
        } else {
            LoadingStateView()
        }
    }

    @ViewBuilder
    private var generation: some View {
        switch model.generation {
        case .generating:
            HStack(spacing: FadioSpacing.xs) {
                ProgressView()
                Text("today.week.insight.generating")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.fadioInk)
            }
            .frame(minHeight: 44)
            .accessibilityElement(children: .combine)
        case .needsOpenAIKey:
            Text("today.insight.needsKey")
                .font(.subheadline)
                .foregroundStyle(.fadioInk2)
                .fixedSize(horizontal: false, vertical: true)
            Button("today.insight.addKey", action: openKeySettings)
                .buttonStyle(.fadioSecondary)
        case .failed(let error):
            SheetError(message: error.userMessage)
            generateButton
        default:
            generateButton
        }
    }

    private var generateButton: some View {
        Button {
            Task { await model.generate() }
        } label: {
            Label("today.week.insight.generate", systemImage: "sparkles")
        }
        .buttonStyle(.fadioPrimary)
    }

    private func periodLabel(start: String, end: String?, type: String?) -> String {
        guard let s = DayKey(String(start.prefix(10))) else { return start }
        let style = Date.FormatStyle.dateTime.day().month(.abbreviated)
        let first = TodayText.format(s, context: context, style)
        // Sans date de fin, un bilan hebdomadaire couvre sept jours : on affiche la période entière.
        let last = end.flatMap { DayKey(String($0.prefix(10))) }
            ?? (type?.lowercased().hasPrefix("week") == true ? s.adding(days: 6) : nil)
        if let last { return "\(first) – \(TodayText.format(last, context: context, style))" }
        return first
    }
}

/// Dates ISO renvoyées par l'API.
enum CelebrationDates {
    static func parse(_ text: String) -> Date? {
        let withFraction = ISO8601DateFormatter()
        withFraction.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return withFraction.date(from: text) ?? ISO8601DateFormatter().date(from: text)
    }
}
