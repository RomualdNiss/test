import CryptoKit
import Foundation

/// Le nonce de Sign in with Apple : Apple reçoit son empreinte SHA-256, Supabase le nonce brut.
struct AppleNonce {
    let raw: String

    init() {
        let charset = Array("0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz-._")
        var generator = SystemRandomNumberGenerator()
        raw = String((0..<32).map { _ in charset[Int(generator.next(upperBound: UInt(charset.count)))] })
    }

    var sha256: String {
        SHA256.hash(data: Data(raw.utf8)).map { String(format: "%02x", $0) }.joined()
    }
}
