import SwiftUI
import UIKit
import ImageIO
import FadioFeatures

/// Les animations d'exercices : d'abord le GIF validé du FADIO Studio embarqué (`Resources/Exercises/<id>.gif`,
/// décrit par `exercise-gifs.json`), sinon le `gifUrl` du catalogue s'il est une adresse complète, sinon un symbole.
@MainActor
enum ExerciseMedia {
    /// L'index des GIF embarqués, lu une fois. Vide tant qu'aucune version du Studio n'est validée.
    static let index: ExerciseMediaIndex = {
        let url = Bundle.main.url(forResource: "exercise-gifs", withExtension: "json")
        return ExerciseMediaIndex(data: url.flatMap { try? Data(contentsOf: $0) })
    }()

    /// Le fichier GIF embarqué d'un exercice.
    static func bundledURL(for exercise: Exercise) -> URL? {
        guard let id = index.mediaID(for: exercise) else { return nil }
        return Bundle.main.url(forResource: id, withExtension: "gif")
    }

    /// Le GIF du catalogue, seulement s'il s'agit d'une adresse https complète.
    static func remoteURL(for exercise: Exercise) -> URL? {
        guard let raw = exercise.gifUrl, raw.lowercased().hasPrefix("https://") else { return nil }
        return URL(string: raw)
    }

    static func hasMedia(_ exercise: Exercise?) -> Bool {
        guard let exercise else { return false }
        return bundledURL(for: exercise) != nil || remoteURL(for: exercise) != nil
    }

    /// Cache mémoire des GIF décodés (le même exercice revient à chaque série).
    private static var cache: [URL: UIImage] = [:]

    static func cached(_ url: URL) -> UIImage? { cache[url] }

    static func store(_ image: UIImage, for url: URL) {
        if cache.count > 24 { cache.removeAll() }
        cache[url] = image
    }

    /// Décode un GIF animé (images et durées) ; `stillOnly` : la première image seulement (Réduire les animations).
    nonisolated static func decode(_ data: Data, stillOnly: Bool) -> UIImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        let count = CGImageSourceGetCount(source)
        guard count > 0 else { return nil }
        if stillOnly || count == 1 {
            guard let first = CGImageSourceCreateImageAtIndex(source, 0, nil) else { return nil }
            return UIImage(cgImage: first)
        }
        var frames: [UIImage] = []
        var total: Double = 0
        for index in 0..<count {
            guard let image = CGImageSourceCreateImageAtIndex(source, index, nil) else { continue }
            frames.append(UIImage(cgImage: image))
            total += frameDelay(source, index)
        }
        guard !frames.isEmpty else { return nil }
        return UIImage.animatedImage(with: frames, duration: max(total, 0.1 * Double(frames.count)))
    }

    nonisolated private static func frameDelay(_ source: CGImageSource, _ index: Int) -> Double {
        guard let properties = CGImageSourceCopyPropertiesAtIndex(source, index, nil) as? [CFString: Any],
              let gif = properties[kCGImagePropertyGIFDictionary] as? [CFString: Any] else { return 0.1 }
        let unclamped = gif[kCGImagePropertyGIFUnclampedDelayTime] as? Double
        let clamped = gif[kCGImagePropertyGIFDelayTime] as? Double
        let delay = unclamped ?? clamped ?? 0.1
        return delay < 0.02 ? 0.1 : delay
    }
}

/// Un `UIImageView` qui joue une image animée, à la taille que SwiftUI lui donne.
private struct AnimatedImageView: UIViewRepresentable {
    let image: UIImage

    func makeUIView(context: Context) -> UIImageView {
        let view = UIImageView()
        view.contentMode = .scaleAspectFit
        view.clipsToBounds = true
        view.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        view.setContentCompressionResistancePriority(.defaultLow, for: .vertical)
        view.isAccessibilityElement = false
        return view
    }

    func updateUIView(_ view: UIImageView, context: Context) {
        if view.image !== image {
            view.image = image
            if image.images != nil { view.startAnimating() }
        }
    }
}

/// L'animation d'un exercice, ou son symbole s'il n'y en a pas. Décorative : le nom porte le libellé.
struct ExerciseGIFView: View {
    let exercise: Exercise?
    var cornerRadius: CGFloat = FadioRadius.card
    var symbolSize: CGFloat = 40

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var image: UIImage?
    @State private var failed = false

    private static let placeholderSymbol = "figure.strengthtraining.traditional"

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                // Le fond blanc est celui des animations ; le symbole seul suit le thème.
                .fill(image == nil ? Color.fadioViolet.opacity(0.16) : Color.white)
            if let image {
                AnimatedImageView(image: image)
                    .padding(symbolSize < 40 ? 2 : FadioSpacing.xs)
            } else if failed || !ExerciseMedia.hasMedia(exercise) {
                Image(systemName: Self.placeholderSymbol)
                    .font(.system(size: symbolSize, weight: .semibold))
                    .foregroundStyle(Color.fadioViolet)
            } else {
                ProgressView()
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        .accessibilityHidden(true)
        .task(id: taskKey) { await load() }
    }

    private var taskKey: String { (exercise?.id ?? "") + (reduceMotion ? "-still" : "") }

    private func load() async {
        image = nil
        failed = false
        guard let exercise else { return }
        let stillOnly = reduceMotion
        if let url = ExerciseMedia.bundledURL(for: exercise) ?? ExerciseMedia.remoteURL(for: exercise) {
            let key = stillOnly ? url.appendingPathExtension("still") : url
            if let cached = ExerciseMedia.cached(key) {
                image = cached
                return
            }
            let data: Data?
            if url.isFileURL {
                data = try? Data(contentsOf: url)
            } else {
                data = try? await URLSession.shared.data(from: url).0
            }
            let decoded: UIImage? = await Task.detached(priority: .userInitiated) {
                data.flatMap { ExerciseMedia.decode($0, stillOnly: stillOnly) }
            }.value
            if let decoded {
                ExerciseMedia.store(decoded, for: key)
                image = decoded
            } else {
                failed = true
            }
        } else {
            failed = true
        }
    }
}
