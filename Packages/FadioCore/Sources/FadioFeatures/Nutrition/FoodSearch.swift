import Foundation

/// Fusionne et trie les résultats de recherche (catalogue, Open Food Facts, historique).
public enum FoodSearchRanking {
    /// Le texte comparé : minuscules, sans accents ni espaces superflus.
    public static func normalize(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "fr_FR"))
            .lowercased()
            .split(whereSeparator: \.isWhitespace)
            .joined(separator: " ")
    }

    /// Un score de pertinence : nom identique > commence par > un mot commence par > contient.
    static func score(_ food: Food, query: String) -> Int {
        let name = normalize(food.name)
        let q = normalize(query)
        guard !q.isEmpty else { return 0 }
        if name == q { return 400 }
        if name.hasPrefix(q) { return 300 }
        if name.split(separator: " ").contains(where: { $0.hasPrefix(q) }) { return 200 }
        if name.contains(q) { return 100 }
        if let brand = food.brand, normalize(brand).contains(q) { return 50 }
        return 0
    }

    /// Les résultats dans l'ordre affiché : pertinence, puis aliments déjà utilisés, puis les miens,
    /// puis le catalogue avant Open Food Facts. Les doublons (même id ou même code-barres) sont retirés.
    public static func merge(catalog: [Food], external: [Food], history: [FoodHistoryItem], query: String) -> [Food] {
        let usedKeys = Dictionary(history.map { ($0.food.stableKey, $0.count ?? 1) }, uniquingKeysWith: +)
        var seen = Set<String>()
        var seenBarcodes = Set<String>()
        var ranked: [(food: Food, rank: (Int, Int, Int, Int, Int))] = []
        for (origin, foods) in [(0, catalog), (1, external)] {
            for food in foods {
                let key = food.stableKey
                if seen.contains(key) { continue }
                if let barcode = food.barcode, !barcode.isEmpty {
                    if seenBarcodes.contains(barcode) { continue }
                    seenBarcodes.insert(barcode)
                }
                seen.insert(key)
                let used = usedKeys[key] ?? 0
                let mine = food.userId != nil ? 1 : 0
                ranked.append((food, (score(food, query: query), min(used, 50), mine, -origin, -ranked.count)))
            }
        }
        return ranked.sorted { $0.rank > $1.rank }.map(\.food)
    }

    /// Faut-il interroger Open Food Facts tout de suite ? (limité à 20 par minute côté serveur)
    /// Oui si la recherche est assez longue et que le catalogue répond peu.
    public static func shouldSearchExternally(query: String, catalogCount: Int) -> Bool {
        normalize(query).count >= 3 && catalogCount < 5
    }

    /// Les aliments de l'historique qui correspondent à la recherche (vide = tous).
    public static func filter(_ history: [FoodHistoryItem], query: String) -> [FoodHistoryItem] {
        let q = normalize(query)
        guard !q.isEmpty else { return history }
        return history.filter { score($0.food, query: q) > 0 }
    }
}
