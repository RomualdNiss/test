import SwiftUI
import FadioFeatures

/// Relire ce que l'IA a reconnu : corriger les noms et poids, décocher, ajouter, puis enregistrer.
struct MealReviewView: View {
    let slotName: String
    let onSave: (ParsedMealEditor) async -> Bool
    let onCancel: () -> Void

    @Environment(\.dismiss) private var dismiss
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
            Form {
                if let summary = editor.summary, !summary.isEmpty {
                    Section {
                        Text(verbatim: summary)
                            .foregroundStyle(.secondary)
                    }
                }
                ForEach($editor.items) { $item in
                    Section {
                        Toggle(isOn: $item.isIncluded) {
                            TextField("nutrition.review.name", text: $item.name)
                                .font(.body.weight(.semibold))
                        }
                        .frame(minHeight: 44)
                        if item.isIncluded {
                            NumberField(titleKey: "nutrition.review.grams", value: gramsBinding($item),
                                        unit: String(localized: "nutrition.unit.g"))
                            if item.foodItemId == nil {
                                NumberField(titleKey: "nutrition.review.kcal", value: $item.kcal,
                                            unit: String(localized: "nutrition.unit.kcal"))
                            } else {
                                Label("nutrition.review.catalog", systemImage: "checkmark.seal")
                                    .font(.footnote)
                                    .foregroundStyle(Color("Success"))
                            }
                            if !item.isComplete {
                                Label("nutrition.review.missingGrams", systemImage: "exclamationmark.circle")
                                    .font(.footnote)
                                    .foregroundStyle(Color("Coral"))
                            }
                        }
                    }
                    .swipeActions {
                        Button(role: .destructive) {
                            editor.remove(id: item.id)
                        } label: {
                            Label("nutrition.action.delete", systemImage: "trash")
                        }
                    }
                }
                Section {
                    Button {
                        editor.addEmptyItem()
                    } label: {
                        Label("nutrition.review.addItem", systemImage: "plus")
                            .frame(minHeight: 44)
                    }
                } footer: {
                    Text("nutrition.review.footer")
                }
            }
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
                VStack(spacing: 6) {
                    if editor.estimatedKcal > 0 {
                        Text("nutrition.review.total \(NutritionText.kcal(editor.estimatedKcal))")
                            .font(.footnote.monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                    Button {
                        Task {
                            isSaving = true
                            let ok = await onSave(editor)
                            isSaving = false
                            if ok { dismiss() }
                        }
                    } label: {
                        Text("nutrition.detail.add \(slotName)")
                            .frame(maxWidth: .infinity, minHeight: 44)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                    .disabled(!editor.canSave || isSaving)
                }
                .padding()
                .background(.bar)
            }
        }
        .interactiveDismissDisabled(isSaving)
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
            HStack(spacing: 12) {
                ProgressView()
                Text("nutrition.ai.analyzing")
            }
            .frame(minHeight: 44)
            .accessibilityElement(children: .combine)
        case .nothingFound:
            VStack(alignment: .leading, spacing: 8) {
                Text("nutrition.ai.nothing")
                Button("nutrition.ai.manual", action: enterManually)
                    .buttonStyle(.borderless)
                    .frame(minHeight: 44)
            }
        case .notConfigured:
            VStack(alignment: .leading, spacing: 8) {
                Label("nutrition.ai.notConfigured.title", systemImage: "key")
                    .font(.body.weight(.semibold))
                Text("nutrition.ai.notConfigured.message")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                Button("nutrition.ai.notConfigured.action", action: openKeySettings)
                    .buttonStyle(.bordered)
                    .frame(minHeight: 44)
                Button("nutrition.ai.manual", action: enterManually)
                    .buttonStyle(.borderless)
                    .frame(minHeight: 44)
            }
        case .offline:
            VStack(alignment: .leading, spacing: 8) {
                Label("nutrition.ai.offline", systemImage: "wifi.slash")
                Button("nutrition.ai.manual", action: enterManually)
                    .buttonStyle(.bordered)
                    .frame(minHeight: 44)
            }
        case .failed(let error):
            VStack(alignment: .leading, spacing: 8) {
                Text(verbatim: error.userMessage)
                HStack {
                    Button("action.retry") { Task { await retry() } }
                        .buttonStyle(.bordered)
                    Button("nutrition.ai.manual", action: enterManually)
                        .buttonStyle(.borderless)
                }
                .frame(minHeight: 44)
            }
        }
    }
}
