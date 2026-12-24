import SwiftUI
import FadioFeatures

/// Relire ce que l'IA a reconnu : corriger les noms et poids, décocher, ajouter, puis enregistrer.
/// Une carte par aliment (poids, énergie, macros P/G/L), le total estimé en bas avec l'action.
struct MealReviewView: View {
    let slotName: String
    let onSave: (ParsedMealEditor) async -> Bool
    let onCancel: () -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var editor: ParsedMealEditor
    @State private var isSaving = false

    init(editor: ParsedMealEditor, slotName: String, onSave: @escaping (ParsedMealEditor) async -> Bool,
         onCancel: @escaping () -> Void) {
        self.slotName = slotName
        self.onSave = onSave
        self.onCancel = onCancel
        _editor = State(initialValue: editor)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: FadioSpacing.s) {
                    if let summary = editor.summary, !summary.isEmpty {
                        summaryCard(summary)
                    }
                    ForEach($editor.items) { $item in
                        itemCard($item)
                    }
                    Button {
                        editor.addEmptyItem()
                        Haptics.tap()
                    } label: {
                        Label("nutrition.review.addItem", systemImage: "plus")
                    }
                    .buttonStyle(.fadioSecondaryWide)
                    Text("nutrition.review.footer")
                        .font(.footnote)
                        .foregroundStyle(.fadioInk2)
                        .padding(.horizontal, FadioSpacing.xxs)
                }
                .padding(FadioSpacing.m)
            }
            .scrollDismissesKeyboard(.interactively)
            .keyboardDoneButton()
            .background(Color.fadioBackground.ignoresSafeArea())
            .navigationTitle("nutrition.review.title")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("action.cancel") {
                        onCancel()
                        dismiss()
                    }
                }
            }
            .safeAreaInset(edge: .bottom) {
                totalPanel
            }
        }
        .interactiveDismissDisabled(isSaving)
    }

    // MARK: Parties

    private func summaryCard(_ summary: String) -> some View {
        FadioCard(style: .tinted(.fadioViolet)) {
            HStack(alignment: .top, spacing: FadioSpacing.s) {
                FadioIconBadge(systemName: "sparkles", color: .fadioViolet, size: 32)
                Text(verbatim: summary)
                    .font(.subheadline)
                    .foregroundStyle(.fadioInk)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func itemCard(_ item: Binding<EditableMealItem>) -> some View {
        let value = item.wrappedValue
        return FadioCard(spacing: FadioSpacing.xs) {
            HStack(alignment: .center, spacing: FadioSpacing.s) {
                Toggle(isOn: item.isIncluded) {
                    TextField("nutrition.review.name", text: item.name)
                        .font(.headline)
                        .foregroundStyle(.fadioInk)
                }
                .tint(Color.fadioViolet)
                .frame(minHeight: 44)
                Button {
                    editor.remove(id: value.id)
                    Haptics.warning()
                } label: {
                    Image(systemName: "trash")
                        .font(.body.weight(.semibold))
                        .foregroundStyle(.fadioCoralText)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text("nutrition.review.remove \(displayName(value))"))
            }
            if value.isIncluded {
                Divider().overlay(Color.fadioLine)
                NumberField(titleKey: "nutrition.review.grams", value: gramsBinding(item),
                            unit: String(localized: "nutrition.unit.g"))
                if value.foodItemId == nil {
                    NumberField(titleKey: "nutrition.review.kcal", value: item.kcal,
                                unit: String(localized: "nutrition.unit.kcal"))
                } else {
                    Label {
                        Text("nutrition.review.catalog")
                    } icon: {
                        Image(systemName: "checkmark.seal.fill")
                            .foregroundStyle(.fadioSuccess)
                    }
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.fadioSuccessText)
                }
                if value.hasMacros {
                    ItemMacrosLine(values: value.nutrition)
                }
                if !value.isComplete {
                    Label("nutrition.review.missingGrams", systemImage: "exclamationmark.circle.fill")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(.fadioCoralText)
                }
            }
        }
        .opacity(value.isIncluded ? 1 : 0.7)
    }

    private var totalPanel: some View {
        let totals = editor.estimatedTotals
        return VStack(alignment: .leading, spacing: FadioSpacing.xs) {
            if editor.estimatedKcal > 0 {
                let layout = typeSize.isAccessibilitySize
                    ? AnyLayout(VStackLayout(alignment: .leading, spacing: FadioSpacing.xxs))
                    : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: FadioSpacing.s))
                layout {
                    Text("nutrition.review.total \(NutritionText.kcal(editor.estimatedKcal))")
                        .font(.headline.monospacedDigit())
                        .foregroundStyle(.fadioInk)
                    if !typeSize.isAccessibilitySize { Spacer(minLength: 0) }
                    if hasMacros(totals) {
                        ItemMacrosLine(values: totals)
                    }
                }
                if hasMacros(totals) {
                    FadioMacroStack(protein: MacroKey.protein.grams(in: totals), carbs: MacroKey.carbs.grams(in: totals),
                                    fat: MacroKey.fat.grams(in: totals), height: 8)
                }
            }
            Button {
                Task {
                    isSaving = true
                    let ok = await onSave(editor)
                    isSaving = false
                    if ok {
                        Haptics.success()
                        dismiss()
                    } else {
                        Haptics.warning()
                    }
                }
            } label: {
                if isSaving {
                    ProgressView().tint(Color.white)
                } else {
                    Text("nutrition.detail.add \(slotName)")
                }
            }
            .buttonStyle(.fadioPrimary)
            .disabled(!editor.canSave || isSaving)
        }
        .padding(.horizontal, FadioSpacing.m)
        .padding(.top, FadioSpacing.s)
        .padding(.bottom, FadioSpacing.xs)
        .background(.bar)
    }

    private func hasMacros(_ values: NutritionValues) -> Bool {
        values.protein != nil || values.carbs != nil || values.fat != nil
    }

    private func displayName(_ item: EditableMealItem) -> String {
        let name = item.name.trimmingCharacters(in: .whitespacesAndNewlines)
        return name.isEmpty ? String(localized: "nutrition.edit.unnamed") : name
    }

    /// Le poids passe par `setGrams` : une estimation libre suit le poids.
    private func gramsBinding(_ item: Binding<EditableMealItem>) -> Binding<Double?> {
        Binding(get: { item.wrappedValue.grams }, set: { item.wrappedValue.setGrams($0) })
    }
}

/// L'état de l'analyse IA, dans la liste « Ajouter à un repas » ou sous le viseur.
struct AnalysisStatusView: View {
    let state: MealAnalysisState
    let retry: () async -> Void
    let openKeySettings: () -> Void
    let enterManually: () -> Void

    var body: some View {
        switch state {
        case .idle, .review:
            EmptyView()
        // Dans une ligne de `List`, chaque bouton a un style explicite : sinon toute la ligne déclenche les boutons.
        case .analyzing:
            HStack(spacing: FadioSpacing.s) {
                ProgressView()
                Text("nutrition.ai.analyzing")
            }
            .frame(minHeight: 44)
            .accessibilityElement(children: .combine)
        case .nothingFound:
            VStack(alignment: .leading, spacing: FadioSpacing.xs) {
                Label("nutrition.ai.nothing", systemImage: "questionmark.circle")
                Button("nutrition.ai.manual", action: enterManually)
                    .buttonStyle(.fadioSecondary)
            }
        case .notConfigured:
            VStack(alignment: .leading, spacing: FadioSpacing.xs) {
                Label("nutrition.ai.notConfigured.title", systemImage: "key.fill")
                    .font(.body.weight(.semibold))
                Text("nutrition.ai.notConfigured.message")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: FadioSpacing.xs) { notConfiguredButtons }
                    VStack(alignment: .leading, spacing: FadioSpacing.xs) { notConfiguredButtons }
                }
            }
        case .offline:
            VStack(alignment: .leading, spacing: FadioSpacing.xs) {
                Label("nutrition.ai.offline", systemImage: "wifi.slash")
                Button("nutrition.ai.manual", action: enterManually)
                    .buttonStyle(.fadioSecondary)
            }
        case .failed(let error):
            VStack(alignment: .leading, spacing: FadioSpacing.xs) {
                Label {
                    Text(verbatim: error.userMessage)
                } icon: {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(.fadioCoral)
                }
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: FadioSpacing.xs) { failedButtons }
                    VStack(alignment: .leading, spacing: FadioSpacing.xs) { failedButtons }
                }
            }
        }
    }

    @ViewBuilder
    private var notConfiguredButtons: some View {
        Button("nutrition.ai.notConfigured.action", action: openKeySettings)
            .buttonStyle(.fadioSecondary)
        Button("nutrition.ai.manual", action: enterManually)
            .buttonStyle(FadioSecondaryButtonStyle(color: .clear))
    }

    @ViewBuilder
    private var failedButtons: some View {
        Button("action.retry") { Task { await retry() } }
            .buttonStyle(.fadioSecondary)
        Button("nutrition.ai.manual", action: enterManually)
            .buttonStyle(FadioSecondaryButtonStyle(color: .clear))
    }
}
