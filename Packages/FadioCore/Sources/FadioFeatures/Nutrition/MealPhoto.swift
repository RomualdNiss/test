import Foundation

/// Préparer une photo d'assiette pour l'analyse IA (la compression JPEG elle-même est faite par l'app).
public enum MealPhoto {
    /// Côté le plus long visé, en pixels.
    public static let maxSide: Double = 1024
    /// Taille maximale visée pour le JPEG, en octets (le corps part en base64, un tiers plus gros).
    public static let maxBytes = 900_000
    /// Les qualités JPEG essayées, de la meilleure à la plus compressée.
    public static let qualities: [Double] = [0.7, 0.55, 0.4, 0.3]

    /// La taille cible, proportions gardées, sans jamais agrandir.
    public static func targetSize(width: Double, height: Double, maxSide: Double = maxSide) -> (width: Double, height: Double) {
        guard width > 0, height > 0 else { return (0, 0) }
        let longest = max(width, height)
        guard longest > maxSide else { return (width.rounded(), height.rounded()) }
        let scale = maxSide / longest
        return ((width * scale).rounded(), (height * scale).rounded())
    }

    /// Choisit le premier JPEG assez léger parmi ceux produits pour chaque qualité (ou le plus léger).
    public static func pick(_ encodings: [Data]) -> Data? {
        encodings.first { $0.count <= maxBytes } ?? encodings.min { $0.count < $1.count }
    }

    /// La data URL envoyée à `parse-meal`.
    public static func dataURL(jpeg: Data) -> String {
        "data:image/jpeg;base64,\(jpeg.base64EncodedString())"
    }
}
