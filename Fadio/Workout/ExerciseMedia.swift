import SwiftUI
import UIKit
import ImageIO
import FadioFeatures

/// Les dessins d'exercices du FADIO Studio, embarqués dans l'app (`Resources/ExerciseMedia/`) : deux poses, une
/// vignette, et une vraie animation pour quelques mouvements. Aucune image ne vient du réseau.
@MainActor
enum ExerciseMedia {
    /// L'index des dessins, lu une fois.
    static let index = ExerciseMediaIndex(data: url("index", "json").flatMap { try? Data(contentsOf: $0) })

    static func hasMedia(_ exercise: Exercise?) -> Bool {
        exercise.flatMap(index.mediaID) != nil
    }

    nonisolated static func url(_ name: String, _ type: String = "webp") -> URL? {
        Bundle.main.url(forResource: name, withExtension: type, subdirectory: "ExerciseMedia")
    }

    private static let thumbs = NSCache<NSString, UIImage>()

    static func cachedThumb(_ id: String) -> UIImage? { thumbs.object(forKey: id as NSString) }

    static func thumb(_ id: String) async -> UIImage? {
        if let cached = cachedThumb(id) { return cached }
        guard let image = await Self.image(id + "-p") else { return nil }
        thumbs.setObject(image, forKey: id as NSString)
        return image
    }

    /// Une image prête à dessiner, décodée hors du fil principal.
    nonisolated static func image(_ name: String) async -> UIImage? {
        guard let path = url(name)?.path, let image = UIImage(contentsOfFile: path) else { return nil }
        return await image.byPreparingForDisplay()
    }
}

/// Une animation WebP lue image par image, pour ne jamais les garder toutes en mémoire.
private actor ExerciseClip {
    private let source: CGImageSource
    let count: Int

    init?(_ name: String) {
        guard let url = ExerciseMedia.url(name),
              let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        let count = CGImageSourceGetCount(source)
        guard count > 1 else { return nil }
        self.source = source
        self.count = count
    }

    func frame(_ index: Int) -> (image: UIImage, seconds: Double)? {
        let options = [kCGImageSourceShouldCacheImmediately: true] as CFDictionary
        guard let image = CGImageSourceCreateImageAtIndex(source, index, options) else { return nil }
        let properties = CGImageSourceCopyPropertiesAtIndex(source, index, nil) as? [CFString: Any]
        let webp = properties?[kCGImagePropertyWebPDictionary] as? [CFString: Any]
        let delay = (webp?[kCGImagePropertyWebPUnclampedDelayTime] ?? webp?[kCGImagePropertyWebPDelayTime]) as? Double
        return (UIImage(cgImage: image), max(delay ?? 0.1, 0.02))
    }
}

/// Le fond commun des dessins : blanc sous une image (c'est celui des dessins), teinté comme le thème sous un symbole.
private struct ExerciseMediaFrame<Content: View>: View {
    let showsImage: Bool
    let cornerRadius: CGFloat
    @ViewBuilder let content: Content

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .fill(showsImage ? Color.white : Color.fadioViolet.opacity(0.16))
            content
        }
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        .accessibilityHidden(true)
    }
}

private struct ExerciseSymbol: View {
    let size: CGFloat

    var body: some View {
        Image(systemName: "figure.strengthtraining.traditional")
            .font(.system(size: size, weight: .semibold))
            .foregroundStyle(Color.fadioViolet)
    }
}

/// La vignette d'un exercice (listes, séance), ou son symbole s'il n'a pas de dessin. Décorative : le nom porte le libellé.
struct ExerciseThumb: View {
    let exercise: Exercise?
    var cornerRadius: CGFloat = 14
    var symbolSize: CGFloat = 22

    @State private var loaded: (id: String, image: UIImage)?

    var body: some View {
        let id = exercise.flatMap(ExerciseMedia.index.mediaID)
        let image = id.flatMap { id in loaded?.id == id ? loaded?.image : ExerciseMedia.cachedThumb(id) }
        ExerciseMediaFrame(showsImage: id != nil, cornerRadius: cornerRadius) {
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFit()
                    .padding(2)
            } else if id == nil {
                ExerciseSymbol(size: symbolSize)
            }
        }
        .task(id: id) {
            guard let id, let image = await ExerciseMedia.thumb(id), !Task.isCancelled else { return }
            loaded = (id, image)
        }
    }
}

/// Le mouvement d'un exercice : pose de départ, fondu, pose finale, puis retour. « Réduire les animations » montre les
/// deux poses côte à côte. Décorative : les consignes disent la même chose.
struct ExerciseAnimationView: View {
    let exercise: Exercise?
    var cornerRadius: CGFloat = FadioRadius.card

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var start: UIImage?
    @State private var end: UIImage?
    @State private var frame: UIImage?
    @State private var showsEnd = false

    /// Rythme du Studio : 1,84 s par pose, 0,16 s de fondu.
    private static let hold = Duration.milliseconds(1840)
    private static let fade = 0.16

    private struct Playback: Hashable {
        let id: String?
        let still: Bool
    }

    var body: some View {
        let id = exercise.flatMap(ExerciseMedia.index.mediaID)
        ExerciseMediaFrame(showsImage: id != nil, cornerRadius: cornerRadius) {
            if id == nil {
                ExerciseSymbol(size: 40)
            } else if reduceMotion {
                HStack(spacing: FadioSpacing.xs) {
                    pose(start)
                    pose(end)
                }
                .padding(FadioSpacing.xs)
            } else {
                ZStack {
                    if let frame {
                        pose(frame)
                    } else {
                        pose(start)
                        // La pose finale est opaque : la fondre par-dessus suffit, sans voile blanc entre les deux.
                        pose(end).opacity(showsEnd ? 1 : 0)
                    }
                }
                .padding(FadioSpacing.xs)
            }
        }
        .task(id: Playback(id: id, still: reduceMotion)) { await play(id) }
    }

    @ViewBuilder
    private func pose(_ image: UIImage?) -> some View {
        if let image {
            Image(uiImage: image)
                .resizable()
                .scaledToFit()
        } else {
            Color.clear
        }
    }

    private func play(_ id: String?) async {
        (start, end, frame, showsEnd) = (nil, nil, nil, false)
        guard let id else { return }
        async let first = ExerciseMedia.image(id + "-0")
        async let last = ExerciseMedia.image(id + "-1")
        (start, end) = await (first, last)
        guard !reduceMotion else { return }

        if let clip = ExerciseClip(id) {
            while !Task.isCancelled {
                for index in 0..<clip.count {
                    guard let next = await clip.frame(index), !Task.isCancelled else { return }
                    frame = next.image
                    try? await Task.sleep(for: .seconds(next.seconds))
                }
            }
            return
        }
        while true {
            do { try await Task.sleep(for: Self.hold) } catch { return }
            withAnimation(.linear(duration: Self.fade)) { showsEnd.toggle() }
            do { try await Task.sleep(for: .seconds(Self.fade)) } catch { return }
        }
    }
}
