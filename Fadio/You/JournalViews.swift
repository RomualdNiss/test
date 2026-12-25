import SwiftUI
import UniformTypeIdentifiers
import FadioFeatures

// Le tableau du journal : la date reste à gauche, le reste défile ; les colonnes se choisissent et se rangent.

/// Le tableau. La colonne des dates ne bouge pas quand on fait défiler les autres.
struct JournalTable: View {
    let rows: [JournalRow]
    let columns: [JournalColumn]
    let context: FadioContext
    let open: (DayKey) -> Void

    @ScaledMetric(relativeTo: .subheadline) private var dateWidth: CGFloat = 66
    @ScaledMetric(relativeTo: .subheadline) private var columnWidth: CGFloat = 78
    @ScaledMetric(relativeTo: .subheadline) private var textWidth: CGFloat = 140
    @ScaledMetric(relativeTo: .subheadline) private var rowHeight: CGFloat = 48
    @ScaledMetric(relativeTo: .caption) private var headerHeight: CGFloat = 40

    var body: some View {
        FadioCard(padding: 0) {
            HStack(alignment: .top, spacing: 0) {
                dates
                Rectangle()
                    .fill(Color.fadioLine)
                    .frame(width: 1)
                ScrollView(.horizontal) {
                    values
                }
                .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
            }
            .fixedSize(horizontal: false, vertical: true)
            .clipShape(RoundedRectangle(cornerRadius: FadioRadius.card, style: .continuous))
        }
        .accessibilityIdentifier("you.journal.tableCard")
    }

    /// La colonne fixe. VoiceOver y lit toute la ligne : le reste du tableau lui est caché.
    private var dates: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("you.journal.date")
                .font(.caption.weight(.heavy))
                .foregroundStyle(Color.fadioInk2)
                .padding(.leading, FadioSpacing.s)
                .frame(width: dateWidth + FadioSpacing.s, height: headerHeight, alignment: .leading)
                .accessibilityHidden(true)
            ForEach(rows) { row in
                Button {
                    open(row.day)
                } label: {
                    context.dayText(context.startOfDay(row.day), dayStyle)
                        .font(.subheadline.weight(.bold))
                        .monospacedDigit()
                        .foregroundStyle(Color.fadioVioletText)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                        .padding(.leading, FadioSpacing.s)
                        .frame(width: dateWidth + FadioSpacing.s, height: rowHeight, alignment: .leading)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .overlay(alignment: .top) { line }
                .accessibilityValue(summary(row))
                .accessibilityHint(Text("you.journal.openDay"))
            }
        }
    }

    private var values: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 0) {
                ForEach(columns, id: \.self) { column in
                    Text(YouJournalText.column(column))
                        .font(.caption.weight(.heavy))
                        .foregroundStyle(Color.fadioInk2)
                        .lineLimit(2)
                        .minimumScaleFactor(0.8)
                        .padding(.leading, FadioSpacing.s)
                        .frame(width: width(column), height: headerHeight, alignment: .leading)
                }
            }
            ForEach(rows) { row in
                HStack(spacing: 0) {
                    ForEach(columns, id: \.self) { column in
                        cell(row, column)
                            .padding(.leading, FadioSpacing.s)
                            .frame(width: width(column), height: rowHeight, alignment: .leading)
                    }
                }
                .overlay(alignment: .top) { line }
                .contentShape(Rectangle())
                .onTapGesture { open(row.day) }
            }
        }
        .padding(.trailing, FadioSpacing.s)
        .accessibilityHidden(true)
    }

    private var line: some View {
        Rectangle().fill(Color.fadioLine).frame(height: 1)
    }

    private func width(_ column: JournalColumn) -> CGFloat {
        column.isText ? textWidth : columnWidth
    }

    private func cell(_ row: JournalRow, _ column: JournalColumn) -> some View {
        let text = YouJournalText.value(row, column)
        let isRest = column == .workout && !row.hasWorkout && row.isRest
        return Text(verbatim: text ?? "—")
            .font(.subheadline)
            .monospacedDigit()
            .foregroundStyle(text == nil ? Color.fadioInk3 : (isRest ? Color.fadioInk2 : Color.fadioInk))
            .lineLimit(2)
            .minimumScaleFactor(0.75)
    }

    /// « kcal 1 980, Pas 8 420 » : ce que VoiceOver lit après la date.
    private func summary(_ row: JournalRow) -> Text {
        columns.reduce(Text(verbatim: "")) { text, column in
            guard let value = YouJournalText.value(row, column) else { return text }
            return text + Text(YouJournalText.column(column)) + Text(verbatim: " \(value), ")
        }
    }

    private var dayStyle: Date.FormatStyle {
        var style = Date.FormatStyle.dateTime.weekday(.abbreviated).day()
        style.timeZone = context.timeZone()
        return style
    }
}

/// Les colonnes du tableau : cocher pour montrer, glisser pour ranger.
struct JournalColumnsSheet: View {
    @Bindable var model: JournalModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(model.columns, id: \.self) { column in
                        row(column, isShown: true)
                    }
                    .onMove { model.moveColumns(from: $0, to: $1) }
                } header: {
                    Text("you.journal.columns.shown")
                } footer: {
                    Text("you.journal.columns.footer")
                }
                .listRowBackground(Color.fadioSurface)
                if !model.hiddenColumns.isEmpty {
                    Section("you.journal.columns.hidden") {
                        ForEach(model.hiddenColumns, id: \.self) { column in
                            row(column, isShown: false)
                        }
                    }
                    .listRowBackground(Color.fadioSurface)
                }
                Section {
                    Button("you.journal.columns.reset") {
                        withAnimation { model.resetColumns() }
                    }
                    .disabled(model.columns == JournalColumn.defaults)
                }
                .listRowBackground(Color.fadioSurface)
            }
            // Les poignées sont toujours là : on range sans chercher de mode « Modifier ».
            .environment(\.editMode, .constant(.active))
            .fadioGroupedBackground()
            .navigationTitle("you.journal.columns")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("action.done") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private func checkSymbol(_ isShown: Bool) -> String { isShown ? "checkmark.circle.fill" : "circle" }

    private func row(_ column: JournalColumn, isShown: Bool) -> some View {
        Button {
            Haptics.selection()
            withAnimation { model.toggle(column) }
        } label: {
            HStack(spacing: FadioSpacing.s) {
                Image(systemName: checkSymbol(isShown))
                    .font(.title3)
                    .foregroundStyle(isShown ? Color.fadioViolet : Color.fadioInk3)
                    .accessibilityHidden(true)
                Text(YouJournalText.column(column))
                    .foregroundStyle(Color.fadioInk)
                Spacer(minLength: 0)
            }
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        // Il reste toujours une colonne.
        .disabled(isShown && model.columns.count == 1)
        .accessibilityAddTraits(isShown ? .isSelected : [])
    }
}

/// Le journal en CSV, écrit au moment du partage (Fichiers, Mail, Numbers…).
struct JournalExport: Transferable {
    let name: String
    let csv: String

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(exportedContentType: .commaSeparatedText) { export in
            let url = directory.appendingPathComponent(export.name)
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            try Data(export.csv.utf8).write(to: url, options: .atomic)
            return SentTransferredFile(url)
        }
    }

    private static var directory: URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("fadio-journal", isDirectory: true)
    }

    /// Le journal est personnel : la copie temporaire part quand on quitte l'écran.
    static func removeFiles() {
        try? FileManager.default.removeItem(at: directory)
    }
}

enum YouJournalText {
    static func column(_ column: JournalColumn) -> LocalizedStringKey {
        switch column {
        case .kcal: return "you.journal.column.kcal"
        case .burned: return "you.journal.column.burned"
        case .balance: return "you.journal.column.balance"
        case .steps: return "you.journal.column.steps"
        case .weight: return "you.journal.column.weight"
        case .workout: return "you.journal.column.workout"
        case .minutes: return "you.journal.column.minutes"
        case .protein: return "you.journal.column.protein"
        case .carbs: return "you.journal.column.carbs"
        case .fat: return "you.journal.column.fat"
        case .sleep: return "you.journal.column.sleep"
        case .water: return "you.journal.column.water"
        case .notes: return "you.journal.column.notes"
        }
    }

    /// La valeur d'une case ; nil quand rien n'est noté.
    static func value(_ row: JournalRow, _ column: JournalColumn) -> String? {
        switch column {
        case .kcal: return row.kcalIn.map(Format.whole)
        case .burned: return row.kcalOut.map(Format.whole)
        case .balance: return row.balance.map { $0.formatted(.number.precision(.fractionLength(0)).sign(strategy: .always(includingZero: false))) }
        case .steps: return row.steps.map(Format.whole)
        case .weight: return row.weight.map(Format.kg)
        case .workout:
            if row.hasWorkout { return row.workouts.map { $0.isEmpty ? "✓" : $0 }.joined(separator: " + ") }
            return row.isRest ? String(localized: "you.journal.rest") : nil
        case .minutes: return row.workoutMinutes.map { WorkoutText.duration($0 * 60) }
        case .protein: return row.protein.map(Format.grams)
        case .carbs: return row.carbs.map(Format.grams)
        case .fat: return row.fat.map(Format.grams)
        case .sleep: return row.sleepHours.map { $0.formatted(.number.precision(.fractionLength(0...1))) + " h" }
        case .water: return row.water.map(Format.liters)
        case .notes: return row.notes
        }
    }
}
