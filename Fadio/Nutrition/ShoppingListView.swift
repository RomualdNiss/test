import SwiftUI
import FadioFeatures

/// La liste de courses (maquette `shopHTML`). Pas de route serveur : elle reste sur cet iPhone.
/// Un champ d'ajout, des propositions tirées de mes recettes et de mes habitudes, la liste à cocher, le partage.
struct ShoppingListView: View {
    @Environment(NutritionMemory.self) private var memory
    @Environment(NutritionHomeModel.self) private var home
    @Environment(TodayModel.self) private var today
    @Environment(\.dismiss) private var dismiss

    @State private var newName = ""
    @FocusState private var fieldFocused: Bool

    private var suggestions: [ShoppingItem] {
        ShoppingListBuilder.suggestions(recipes: home.recipes, frequent: home.frequent, existing: memory.shopping)
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    HStack(spacing: FadioSpacing.xs) {
                        TextField("nutrition.shopping.placeholder", text: $newName)
                            .focused($fieldFocused)
                            .submitLabel(.done)
                            .onSubmit(addTyped)
                        Button(action: addTyped) {
                            Image(systemName: "plus.circle.fill")
                                .font(.title2)
                                .foregroundStyle(.fadioViolet)
                                .frame(width: 44, height: 44)
                        }
                        .buttonStyle(.plain)
                        .disabled(newName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        .accessibilityLabel(Text("nutrition.shopping.add"))
                    }
                }

                if !suggestions.isEmpty {
                    Section {
                        ForEach(suggestions) { item in
                            Button {
                                memory.addShopping([item])
                                Haptics.tap()
                            } label: {
                                HStack(spacing: FadioSpacing.s) {
                                    Image(systemName: "plus")
                                        .foregroundStyle(.fadioViolet)
                                        .accessibilityHidden(true)
                                    itemText(item)
                                }
                                .frame(minHeight: 44)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityHint(Text("nutrition.shopping.suggestion.hint"))
                        }
                    } header: {
                        Text("nutrition.shopping.suggestions")
                    }
                }

                ForEach(origins, id: \.self) { origin in
                    let items = memory.shopping.filter { $0.origin == origin }
                    if !items.isEmpty {
                        Section {
                            ForEach(items) { item in
                                row(item)
                                    .swipeActions(edge: .trailing) {
                                        Button(role: .destructive) {
                                            memory.removeShopping(item.id)
                                        } label: {
                                            Label("nutrition.action.delete", systemImage: "trash")
                                        }
                                    }
                            }
                        } header: {
                            Text(title(origin))
                        }
                    }
                }

                if memory.shopping.isEmpty {
                    Section {
                        Text("nutrition.shopping.empty")
                            .font(.subheadline)
                            .foregroundStyle(.fadioInk2)
                    }
                }

                Section {
                    Label("nutrition.device.note", systemImage: "iphone")
                        .font(.footnote)
                        .foregroundStyle(.fadioInk2)
                }
            }
            .scrollContentBackground(.hidden)
            .background(Color.fadioBackground.ignoresSafeArea())
            .navigationTitle(Text("nutrition.shopping.title"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("action.done") { dismiss() }
                }
                ToolbarItemGroup(placement: .secondaryAction) {
                    if !memory.shopping.isEmpty {
                        ShareLink(item: shareText) {
                            Label("nutrition.shopping.share", systemImage: "square.and.arrow.up")
                        }
                    }
                    if memory.shopping.contains(where: \.isChecked) {
                        Button(role: .destructive) {
                            memory.clearCheckedShopping()
                        } label: {
                            Label("nutrition.shopping.clearChecked", systemImage: "checkmark.circle.badge.xmark")
                        }
                    }
                }
            }
            .task { await home.load(day: today.day) }
        }
    }

    private var origins: [ShoppingOrigin] { [.manual, .recipe, .habit] }

    private func title(_ origin: ShoppingOrigin) -> LocalizedStringKey {
        switch origin {
        case .manual: return "nutrition.shopping.section.manual"
        case .recipe: return "nutrition.shopping.section.recipe"
        case .habit: return "nutrition.shopping.section.habit"
        }
    }

    private func row(_ item: ShoppingItem) -> some View {
        Button {
            memory.toggleShopping(item.id)
            Haptics.selection()
        } label: {
            HStack(spacing: FadioSpacing.s) {
                Image(systemName: checkSymbol(item.isChecked))
                    .font(.title3)
                    .foregroundStyle(item.isChecked ? Color.fadioSuccess : Color.fadioInk3)
                    .accessibilityHidden(true)
                itemText(item)
                    .strikethrough(item.isChecked)
                    .opacity(item.isChecked ? 0.6 : 1)
            }
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(item.isChecked ? .isSelected : [])
    }

    private func checkSymbol(_ checked: Bool) -> String {
        if checked { return "checkmark.circle.fill" }
        return "circle"
    }

    private func itemText(_ item: ShoppingItem) -> some View {
        HStack(spacing: 4) {
            Text(verbatim: item.name)
                .foregroundStyle(.fadioInk)
            if let grams = item.grams, grams > 0 {
                Text(verbatim: "· \(Format.grams(grams))")
                    .foregroundStyle(.fadioInk2)
                    .monospacedDigit()
            }
        }
        .font(.body)
    }

    private var shareText: String {
        memory.shopping.filter { !$0.isChecked }.map { item in
            if let grams = item.grams, grams > 0 { return "• \(item.name) (\(Format.grams(grams)))" }
            return "• \(item.name)"
        }.joined(separator: "\n")
    }

    private func addTyped() {
        let name = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return }
        memory.addShopping(name: name)
        newName = ""
        Haptics.tap()
        fieldFocused = true
    }
}
