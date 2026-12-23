import Foundation

/// La photo de profil telle que le serveur la donne : une URL https classique, ou (cas le plus courant,
/// l'app web l'enregistre ainsi) une image intégrée `data:image/jpeg;base64,…` de 350 000 caractères au plus.
/// Seules ces deux formes passent : jamais `file:`, `javascript:` ni un `data:` qui ne serait pas une image.
public enum AvatarLink {
    /// Les types d'image acceptés dans une URL `data:`.
    public static let imageTypes: Set<String> = ["png", "jpeg", "jpg", "webp", "heic", "gif"]
    /// Le plafond du serveur pour une photo envoyée.
    public static let maxUploadLength = 350_000

    /// La photo telle que le serveur l'enregistre (comme l'app web) ; nil si elle est trop lourde.
    public static func dataURL(jpeg: Data) -> String? {
        guard !jpeg.isEmpty else { return nil }
        let text = "data:image/jpeg;base64," + jpeg.base64EncodedString()
        return text.count <= maxUploadLength ? text : nil
    }

    /// Au-delà, on n'essaie pas de décoder (le serveur plafonne à 350 000 caractères).
    public static let maxInlineLength = 500_000

    /// Le texte du serveur rendu sûr : https/http avec un hôte, ou `data:image/<type>;base64,<données>`.
    public static func url(_ text: String?) -> URL? {
        guard let text else { return nil }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        if trimmed.prefix(5).lowercased() == "data:" {
            guard let parts = inlineParts(trimmed) else { return nil }
            // Forme normalisée : le type en minuscules, base64 sans espaces.
            return URL(string: "data:image/\(parts.type);base64,\(parts.payload)")
        }
        guard let url = URL(string: trimmed), let scheme = url.scheme?.lowercased(),
              scheme == "https" || scheme == "http", let host = url.host, !host.isEmpty else { return nil }
        return url
    }

    /// Vrai pour une image intégrée (`data:`), à décoder sur place plutôt qu'à télécharger.
    public static func isInline(_ url: URL) -> Bool {
        url.scheme?.lowercased() == "data"
    }

    /// Vrai pour une photo à télécharger (https/http).
    public static func isRemote(_ url: URL) -> Bool {
        let scheme = url.scheme?.lowercased()
        return scheme == "https" || scheme == "http"
    }

    /// Les octets d'une image intégrée ; `nil` si l'URL n'est pas une image `data:` valide.
    public static func inlineData(_ url: URL) -> Data? {
        guard isInline(url), let parts = inlineParts(url.absoluteString) else { return nil }
        guard let data = Data(base64Encoded: parts.payload), !data.isEmpty else { return nil }
        return data
    }

    /// Clé de cache courte et stable : l'URL distante telle quelle, ou une empreinte (FNV-1a 64 bits + longueur)
    /// d'une image intégrée, pour ne pas garder en mémoire une clé de 350 000 caractères.
    public static func cacheKey(_ url: URL) -> String {
        let text = url.absoluteString
        guard isInline(url) else { return text }
        var hash: UInt64 = 0xcbf2_9ce4_8422_2325
        var length = 0
        for byte in text.utf8 {
            hash ^= UInt64(byte)
            hash = hash &* 0x0000_0100_0000_01b3
            length += 1
        }
        return "inline-\(length)-\(String(hash, radix: 16))"
    }

    /// Le type et les données base64 d'un texte `data:image/<type>[;param];base64,<données>`.
    static func inlineParts(_ text: String) -> (type: String, payload: String)? {
        guard text.count <= maxInlineLength + 64, text.prefix(5).lowercased() == "data:",
              let comma = text.firstIndex(of: ",") else { return nil }
        let header = text[text.index(text.startIndex, offsetBy: 5)..<comma].lowercased()
        let fields = header.split(separator: ";").map { $0.trimmingCharacters(in: .whitespaces) }
        guard let mime = fields.first, mime.hasPrefix("image/"), fields.last == "base64", fields.count >= 2 else { return nil }
        let type = String(mime.dropFirst("image/".count))
        guard imageTypes.contains(type) else { return nil }
        // Les espaces et retours à la ligne éventuels sont retirés ; `%2B`, `%2F`, `%3D` (URL ré-encodée) remis en clair.
        var payload = String(text[text.index(after: comma)...].filter { !$0.isWhitespace })
        if payload.contains("%") {
            payload = payload.replacingOccurrences(of: "%2B", with: "+").replacingOccurrences(of: "%2b", with: "+")
                .replacingOccurrences(of: "%2F", with: "/").replacingOccurrences(of: "%2f", with: "/")
                .replacingOccurrences(of: "%3D", with: "=").replacingOccurrences(of: "%3d", with: "=")
        }
        guard !payload.isEmpty, payload.count <= maxInlineLength,
              payload.unicodeScalars.allSatisfy(isBase64) else { return nil }
        return (type, payload)
    }

    private static func isBase64(_ scalar: Unicode.Scalar) -> Bool {
        switch scalar {
        case "A"..."Z", "a"..."z", "0"..."9", "+", "/", "=": return true
        default: return false
        }
    }
}
