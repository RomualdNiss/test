import Foundation

/// Les groupes de résultats montrés sous la barre Fadio.
public enum BarSearchGroup: String, CaseIterable, Hashable, Sendable {
    case exercises, sessions, routines, screens, foods
}

/// L'ordre d'affichage des groupes. La flèche du champ ouvre toujours le premier résultat du premier groupe.
public enum BarSearchOrder {
    /// - Parameters:
    ///   - found: les groupes qui ont au moins un résultat (les aliments se cherchent toujours).
    ///   - close: ceux dont un résultat correspond vraiment (début d'un mot, terme connu).
    ///   - named: le texte est le nom exact d'un écran de l'app.
    public static func groups(found: Set<BarSearchGroup>, close: Set<BarSearchGroup>, named: Bool) -> [BarSearchGroup] {
        let base: [BarSearchGroup] = [.exercises, .sessions, .routines, .screens]
        var result: [BarSearchGroup] = named ? [.screens] : []
        result += base.filter { close.contains($0) && !result.contains($0) }
        // Rien de vraiment proche (« poulet ») : c'est sans doute un aliment.
        if result.isEmpty { result.append(.foods) }
        result += base.filter { found.contains($0) && !result.contains($0) }
        if !result.contains(.foods) { result.append(.foods) }
        return result
    }
}
