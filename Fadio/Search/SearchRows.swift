import SwiftUI
import FadioFeatures

/// Une ligne de résultat ou de geste : pastille, titre, détail, puis ce qu'on met au bout.
struct FadioRow<Trailing: View>: View {
    let symbol: String
    let color: Color
    let title: AttributedString
    var detail: AttributedString?
    @ViewBuilder let trailing: () -> Trailing

    var body: some View {
        HStack(spacing: FadioSpacing.s) {
            FadioIconBadge(systemName: symbol, color: color, size: 36)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.body.weight(.semibold))
                    .foregroundStyle(.fadioInk)
                    .fixedSize(horizontal: false, vertical: true)
                if let detail {
                    Text(detail)
                        .font(.footnote)
                        .foregroundStyle(.fadioInk2)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            trailing()
        }
        .frame(minHeight: 44)
        .contentShape(Rectangle())
    }
}

/// Le chevron au bout d'une ligne qui ouvre un écran.
struct FadioRowChevron: View {
    var body: some View {
        Image(systemName: "chevron.right")
            .font(.caption.weight(.bold))
            .foregroundStyle(.fadioInk3)
            .accessibilityHidden(true)
    }
}

/// Un résultat (exercice, séance passée, programme), les lettres cherchées en violet.
struct SearchHitRow: View {
    @Environment(GlobalSearchModel.self) private var search
    let hit: SearchHit
    let query: String
    let context: FadioContext

    var body: some View {
        FadioRow(symbol: symbol, color: color, title: SearchHighlight.text(name, query: query),
                 detail: detail.map { SearchHighlight.text($0, query: query) }) {
            FadioRowChevron()
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
    }

    private var name: String {
        switch hit {
        case .session(_, let name, _, _) where name.isEmpty: return String(localized: "today.widget.workout")
        case .exercise(_, let name, _), .session(_, let name, _, _), .routine(_, let name): return name
        }
    }

    private var detail: String? {
        switch hit {
        case .exercise(let id, _, let detail):
            return search.lastSets[id].flatMap { lastTime($0) } ?? detail
        case .session(_, _, let day, let exercise):
            let date = day.map { TodayText.pastDay($0, context: context) }
            guard let exercise else { return date }
            return [String(localized: "today.search.with \(exercise)"), date].compactMap { $0 }.joined(separator: " · ")
        case .routine:
            return String(localized: "today.search.routine")
        }
    }

    private func lastTime(_ set: WorkoutSet) -> String? {
        guard let reps = set.reps, reps > 0 else { return nil }
        let count = Format.whole(Double(reps))
        guard let kg = set.weightKg, kg > 0 else { return String(localized: "today.search.last.reps \(count)") }
        return String(localized: "today.search.last \(Format.load(kg)) \(count)")
    }

    private var symbol: String {
        switch hit {
        case .exercise: return "dumbbell.fill"
        case .session: return "clock.arrow.circlepath"
        case .routine: return "list.bullet.rectangle.fill"
        }
    }

    private var color: Color {
        switch hit {
        case .exercise: return .fadioCoral
        case .session: return .fadioSky
        case .routine: return .fadioViolet
        }
    }
}

extension SearchHit {
    /// Ouvre l'écran du résultat.
    @MainActor
    func open(with router: AppRouter) {
        Haptics.selection()
        switch self {
        case .exercise(let id, let name, _): router.present(.workout(.exerciseProgress(exerciseId: id, name: name)))
        case .session(let id, _, _, _): router.present(.workout(.session(id: id)))
        case .routine(let id, _): router.present(.workout(.routine(id: id)))
        }
    }

    /// Le nom (ou l'exercice de la séance) commence par ce qui est écrit : assez proche pour que « Envoyer » montre
    /// ce résultat au lieu de partir chercher un aliment.
    func isStrong(for query: String) -> Bool {
        let texts: [String]
        switch self {
        case .exercise(_, let name, _), .routine(_, let name): texts = [name]
        case .session(_, let name, _, let exercise): texts = [name, exercise ?? ""]
        }
        return texts.contains { (SearchMatcher.score($0, query: query) ?? 0) >= 2 }
    }
}

enum SearchHighlight {
    /// Met en violet les mots cherchés, sans tenir compte des accents ni des majuscules.
    static func text(_ text: String, query: String) -> AttributedString {
        var result = AttributedString(text)
        for word in query.split(whereSeparator: \.isWhitespace) {
            guard let range = result.range(of: String(word), options: [.caseInsensitive, .diacriticInsensitive]) else { continue }
            result[range].swiftUI.foregroundColor = Color.fadioVioletText
        }
        return result
    }
}
