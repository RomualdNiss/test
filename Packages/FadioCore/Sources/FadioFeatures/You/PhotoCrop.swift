import Foundation
#if canImport(CoreGraphics)
import CoreGraphics
#endif

/// Le cadrage carré d'une photo : zoom et décalage, bornés pour que l'image couvre toujours le carré.
public struct PhotoCrop: Equatable, Sendable {
    public static let maxScale: CGFloat = 4

    public private(set) var scale: CGFloat = 1
    /// Décalage du centre de l'image par rapport au centre du carré, en points d'écran.
    public private(set) var offset = CGSize(width: 0, height: 0)

    public init() {}

    /// La taille d'écran de l'image : elle remplit le carré, puis le zoom s'applique.
    public func displaySize(of image: CGSize, side: CGFloat) -> CGSize {
        let shortest = min(image.width, image.height)
        guard shortest > 0, side > 0 else { return CGSize(width: side, height: side) }
        let ratio = side / shortest * scale
        return CGSize(width: image.width * ratio, height: image.height * ratio)
    }

    public mutating func move(to wanted: CGSize, imageSize: CGSize, side: CGFloat) {
        let size = displaySize(of: imageSize, side: side)
        let maxX = max((size.width - side) / 2, 0), maxY = max((size.height - side) / 2, 0)
        offset = CGSize(width: min(max(wanted.width, -maxX), maxX), height: min(max(wanted.height, -maxY), maxY))
    }

    public mutating func zoom(to wanted: CGFloat, imageSize: CGSize, side: CGFloat) {
        let new = min(max(wanted, 1), Self.maxScale)
        // Le point au centre du carré ne bouge pas.
        let ratio = new / scale
        scale = new
        move(to: CGSize(width: offset.width * ratio, height: offset.height * ratio), imageSize: imageSize, side: side)
    }

    /// Où dessiner l'image dans un carré de `target` pixels pour obtenir exactement ce qui est montré.
    public func drawRect(of image: CGSize, side: CGFloat, target: CGFloat) -> CGRect {
        let size = displaySize(of: image, side: side)
        let k = side > 0 ? target / side : 1
        return CGRect(x: ((side - size.width) / 2 + offset.width) * k, y: ((side - size.height) / 2 + offset.height) * k,
                      width: size.width * k, height: size.height * k)
    }

    /// La taille de travail d'une grande photo : 1 600 px au plus petit côté, proportions gardées.
    public static func previewSize(for image: CGSize) -> CGSize {
        let shortest = min(image.width, image.height)
        guard shortest > 1600 else { return image }
        let ratio = 1600 / shortest
        return CGSize(width: (image.width * ratio).rounded(), height: (image.height * ratio).rounded())
    }
}
