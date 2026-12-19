import Foundation
import Observation

/// Un widget du tableau de bord d'Aujourd'hui. La valeur brute est gardée sur l'iPhone : ne pas la renommer.
public enum DashboardWidget: String, CaseIterable, Codable, Hashable, Identifiable, Sendable {
    /// Le widget héros : balance énergétique (consommé, dépensé, restant).
    case energy
    /// La carte « Maintenant » : la seule chose à faire.
    case now
    /// Les objectifs du jour (mangé, activité, eau, pas, balance).
    case goals
    case macros
    case water
    case steps
    /// Poids, courbe 7 jours et projection.
    case weight
    /// La séance du jour.
    case workout
    /// Sommeil et récupération.
    case sleep
    /// Les séries (streaks).
    case streaks
    /// Le fil du jour (journal).
    case journal
    /// L'aperçu du fil des amis.
    case friends

    public var id: String { rawValue }

    /// La place d'un widget dans la grille à deux colonnes.
    public var size: DashboardWidgetSize {
        switch self {
        case .water, .steps, .weight, .sleep: return .half
        default: return .full
        }
    }
}

public enum DashboardWidgetSize: Equatable, Sendable {
    /// Une colonne sur deux.
    case half
    /// Toute la largeur.
    case full
}

/// Une ligne de la grille : un widget pleine largeur, ou deux demi-widgets côte à côte.
public struct DashboardRow: Equatable, Identifiable, Sendable {
    public let widgets: [DashboardWidget]
    public var id: String { widgets.map(\.rawValue).joined(separator: "+") }

    public init(_ widgets: [DashboardWidget]) {
        self.widgets = widgets
    }
}

/// L'ordre et la visibilité des widgets.
public struct DashboardLayout: Equatable, Sendable {
    /// Les widgets affichés, dans l'ordre.
    public private(set) var visible: [DashboardWidget]

    public static let defaultOrder: [DashboardWidget] = [
        .energy, .now, .goals, .macros, .water, .steps, .weight, .workout, .sleep, .streaks, .journal, .friends,
    ]

    public static let standard = DashboardLayout(visible: defaultOrder)

    public init(visible: [DashboardWidget]) {
        var seen = Set<DashboardWidget>()
        self.visible = visible.filter { seen.insert($0).inserted }
    }

    /// Relit une liste enregistrée : les valeurs inconnues (version plus récente) sont ignorées.
    public init(rawValues: [String]) {
        self.init(visible: rawValues.compactMap(DashboardWidget.init(rawValue:)))
    }

    public var rawValues: [String] { visible.map(\.rawValue) }

    /// Les widgets en réserve (à ajouter), dans l'ordre par défaut.
    public var hidden: [DashboardWidget] {
        Self.defaultOrder.filter { !visible.contains($0) }
    }

    public func isVisible(_ widget: DashboardWidget) -> Bool { visible.contains(widget) }

    /// Retire un widget. Le tableau garde toujours au moins un widget.
    @discardableResult
    public mutating func hide(_ widget: DashboardWidget) -> Bool {
        guard visible.count > 1, let index = visible.firstIndex(of: widget) else { return false }
        visible.remove(at: index)
        return true
    }

    /// Ajoute un widget en bas du tableau.
    @discardableResult
    public mutating func show(_ widget: DashboardWidget) -> Bool {
        guard !visible.contains(widget) else { return false }
        visible.append(widget)
        return true
    }

    /// Déplace un widget d'un cran (négatif = vers le haut). Rend vrai s'il a bougé.
    @discardableResult
    public mutating func move(_ widget: DashboardWidget, by offset: Int) -> Bool {
        guard let index = visible.firstIndex(of: widget) else { return false }
        let target = min(max(index + offset, 0), visible.count - 1)
        guard target != index else { return false }
        visible.remove(at: index)
        visible.insert(widget, at: target)
        return true
    }

    /// Place `widget` à l'endroit de `destination` (glisser-déposer).
    @discardableResult
    public mutating func move(_ widget: DashboardWidget, to destination: DashboardWidget) -> Bool {
        guard widget != destination, let from = visible.firstIndex(of: widget),
              let to = visible.firstIndex(of: destination) else { return false }
        visible.remove(at: from)
        visible.insert(widget, at: to)
        return true
    }

    public func canMove(_ widget: DashboardWidget, by offset: Int) -> Bool {
        guard let index = visible.firstIndex(of: widget) else { return false }
        let target = index + offset
        return target >= 0 && target < visible.count
    }

    /// Les lignes de la grille. Deux demi-widgets qui se suivent partagent une ligne ; un demi-widget seul
    /// prend toute la largeur. En colonne unique (tailles d'accessibilité), un widget par ligne.
    public func rows(singleColumn: Bool, excluding excluded: Set<DashboardWidget> = []) -> [DashboardRow] {
        let widgets = visible.filter { !excluded.contains($0) }
        if singleColumn { return widgets.map { DashboardRow([$0]) } }
        var rows: [DashboardRow] = []
        var pendingHalf: DashboardWidget?
        for widget in widgets {
            if widget.size == .half {
                if let first = pendingHalf {
                    rows.append(DashboardRow([first, widget]))
                    pendingHalf = nil
                } else {
                    pendingHalf = widget
                }
            } else {
                if let first = pendingHalf {
                    rows.append(DashboardRow([first]))
                    pendingHalf = nil
                }
                rows.append(DashboardRow([widget]))
            }
        }
        if let first = pendingHalf { rows.append(DashboardRow([first])) }
        return rows
    }
}

/// Le tableau de bord d'Aujourd'hui : ordre gardé sur cet iPhone (pas de backend), mode édition.
@MainActor
@Observable
public final class DashboardModel {
    public private(set) var layout: DashboardLayout
    public var isEditing = false

    @ObservationIgnored private let store: TodayMemoryStoring
    static let storageKey = "dashboard.widgets"
    static let customizedFlag = "dashboard.customized"

    public init(store: TodayMemoryStoring) {
        self.store = store
        if store.flag(Self.customizedFlag) {
            let saved = DashboardLayout(rawValues: store.strings(for: Self.storageKey))
            layout = saved.visible.isEmpty ? .standard : saved
        } else {
            layout = .standard
        }
    }

    /// Vrai si l'ordre a été changé à la main.
    public var isCustomized: Bool { store.flag(Self.customizedFlag) }

    public func hide(_ widget: DashboardWidget) { update { $0.hide(widget) } }
    public func show(_ widget: DashboardWidget) { update { $0.show(widget) } }
    public func move(_ widget: DashboardWidget, by offset: Int) { update { $0.move(widget, by: offset) } }
    public func move(_ widget: DashboardWidget, to destination: DashboardWidget) { update { $0.move(widget, to: destination) } }

    /// Revient à l'ordre par défaut.
    public func reset() {
        layout = .standard
        store.set([], for: Self.storageKey)
        store.setFlag(false, for: Self.customizedFlag)
    }

    private func update(_ change: (inout DashboardLayout) -> Bool) {
        var next = layout
        guard change(&next) else { return }
        layout = next
        store.set(next.rawValues, for: Self.storageKey)
        store.setFlag(true, for: Self.customizedFlag)
    }
}
