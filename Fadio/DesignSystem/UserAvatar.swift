import SwiftUI
import UIKit
import FadioFeatures

/// L'avatar d'une personne, partout dans l'app : sa photo si elle existe (https ou image intégrée
/// `data:image/…;base64`), sinon ses initiales, sinon une silhouette. Jamais « ? ».
/// Décoratif pour VoiceOver : le nom est lu à côté.
struct UserAvatar: View {
    /// Le fond quand il n'y a pas de photo.
    enum Style {
        /// Violet léger, initiales violettes (listes, fil, classement).
        case tinted
        /// Dégradé Fadio, initiales blanches (moi, en haut d'Aujourd'hui).
        case brand
    }

    let person: PersonRow?
    var size: CGFloat = 40
    var style: Style = .tinted
    @ScaledMetric private var scale: CGFloat = 1
    /// L'image chargée, avec l'URL dont elle vient (une autre personne ne doit pas la reprendre).
    @State private var loaded: LoadedAvatar?

    private let silhouetteSymbol = "person.fill"

    var body: some View {
        let side = size * scale
        let url = person?.avatarURL
        // Lecture du cache mémoire à chaque rendu : une photo déjà vue s'affiche au premier tracé, sans clignoter.
        let image = (loaded?.url == url ? loaded?.image : nil) ?? url.flatMap(AvatarImageLoader.shared.cachedImage)
        ZStack {
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
                    .transition(.opacity)
            } else {
                placeholder(side: side)
            }
        }
        .frame(width: side, height: side)
        .clipShape(Circle())
        .accessibilityHidden(true)
        .task(id: url) {
            guard let url else {
                loaded = nil
                return
            }
            if let hit = AvatarImageLoader.shared.cachedImage(for: url) {
                loaded = LoadedAvatar(url: url, image: hit)
                return
            }
            guard let fetched = await AvatarImageLoader.shared.image(for: url), !Task.isCancelled else { return }
            withAnimation(.easeOut(duration: 0.2)) {
                loaded = LoadedAvatar(url: url, image: fetched)
            }
        }
    }

    /// Initiales (ou silhouette) : affichées aussi pendant le chargement de la photo.
    private func placeholder(side: CGFloat) -> some View {
        let initials = person?.initials ?? ""
        return ZStack {
            background
            if initials.isEmpty {
                Image(systemName: silhouetteSymbol)
                    .font(.system(size: side * 0.46, weight: .semibold))
                    .foregroundStyle(foreground)
            } else {
                Text(verbatim: initials)
                    .font(.system(size: side * (initials.count > 1 ? 0.36 : 0.42), weight: .heavy, design: .rounded))
                    .foregroundStyle(foreground)
                    .minimumScaleFactor(0.6)
                    .lineLimit(1)
            }
        }
    }

    @ViewBuilder
    private var background: some View {
        switch style {
        case .tinted: Circle().fill(Color.fadioViolet.opacity(0.16))
        case .brand: Circle().fill(Color.fadioVioletFill)
        }
    }

    private var foreground: Color {
        switch style {
        case .tinted: return .fadioVioletText
        case .brand: return .white
        }
    }
}

private struct LoadedAvatar {
    let url: URL
    let image: UIImage
}

/// Charge et garde les photos de profil : cache mémoire (NSCache) pour tout, cache disque (URLCache) pour
/// les photos https ; une image intégrée est décodée une fois puis gardée en mémoire sous une clé courte
/// (empreinte, voir `AvatarLink.cacheKey`). Deux avatars de la même personne ne lancent qu'un chargement.
final class AvatarImageLoader: @unchecked Sendable {
    static let shared = AvatarImageLoader()

    /// Côté le plus court gardé en mémoire, en pixels (assez pour 84 pt en @3x).
    private static let maxPixelSide: CGFloat = 256

    private let memory = NSCache<NSString, UIImage>()
    private let session: URLSession
    private let lock = NSLock()
    private var running: [String: Task<UIImage?, Never>] = [:]

    private init() {
        memory.countLimit = 300
        let configuration = URLSessionConfiguration.default
        let directory = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first?
            .appendingPathComponent("avatars", isDirectory: true)
        configuration.urlCache = URLCache(memoryCapacity: 4 * 1024 * 1024, diskCapacity: 60 * 1024 * 1024, directory: directory)
        configuration.requestCachePolicy = .useProtocolCachePolicy
        configuration.timeoutIntervalForRequest = 20
        session = URLSession(configuration: configuration)
    }

    func cachedImage(for url: URL) -> UIImage? {
        memory.object(forKey: AvatarLink.cacheKey(url) as NSString)
    }

    func image(for url: URL) async -> UIImage? {
        let key = AvatarLink.cacheKey(url)
        if let hit = memory.object(forKey: key as NSString) { return hit }
        let task: Task<UIImage?, Never> = lock.withLock {
            if let current = running[key] { return current }
            let session = self.session
            let created = Task.detached(priority: .utility) { () -> UIImage? in
                await Self.fetch(url, session: session)
            }
            running[key] = created
            return created
        }
        let image = await task.value
        lock.withLock { running[key] = nil }
        if let image { memory.setObject(image, forKey: key as NSString) }
        return image
    }

    /// La photo dans sa taille d'origine, pour la voir en grand (jamais gardée en mémoire).
    func fullImage(for url: URL) async -> UIImage? {
        await Self.original(url, session: session)
    }

    private static func fetch(_ url: URL, session: URLSession) async -> UIImage? {
        await original(url, session: session).map(downsized)
    }

    private static func original(_ url: URL, session: URLSession) async -> UIImage? {
        let data: Data
        if AvatarLink.isInline(url) {
            guard let inline = AvatarLink.inlineData(url) else { return nil }
            data = inline
        } else if AvatarLink.isRemote(url) {
            guard let result = try? await session.data(from: url),
                  let response = result.1 as? HTTPURLResponse, (200..<300).contains(response.statusCode) else { return nil }
            data = result.0
        } else {
            return nil
        }
        return UIImage(data: data)
    }

    /// Réduit une grande photo (souvent 1 000 px et plus) à la taille utile, proportions gardées.
    private static func downsized(_ image: UIImage) -> UIImage {
        let pixels = CGSize(width: image.size.width * image.scale, height: image.size.height * image.scale)
        let shortest = min(pixels.width, pixels.height)
        guard shortest > maxPixelSide, shortest > 0 else { return image }
        let ratio = maxPixelSide / shortest
        let target = CGSize(width: (pixels.width * ratio).rounded(), height: (pixels.height * ratio).rounded())
        return image.preparingThumbnail(of: target) ?? image
    }
}
