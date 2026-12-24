import SwiftUI
import Supabase

/// Google passe par sa page web, dans la fenêtre sécurisée d'iOS, puis revient dans l'app.
enum GoogleSignIn {
    /// Le retour dans l'app. Doit figurer dans les « Redirect URLs » de Supabase.
    static let callback = URL(string: "fadiotest://auth-callback")!

    /// Vrai si Google est activé côté serveur : tant qu'il ne l'est pas, le bouton reste caché.
    static func isAvailable(_ config: AppConfig) async -> Bool {
        struct Settings: Decodable {
            let external: [String: Bool]
        }
        var request = URLRequest(url: config.supabaseURL.appending(path: "auth/v1/settings"), timeoutInterval: 10)
        request.setValue(config.supabaseAnonKey, forHTTPHeaderField: "apikey")
        guard let (data, _) = try? await URLSession.shared.data(for: request),
              let settings = try? JSONDecoder().decode(Settings.self, from: data) else { return false }
        return settings.external["google"] == true
    }

    static func signIn(_ auth: AuthClient) async throws {
        // Toujours demander quel compte : sinon Google reprend le dernier sans rien dire.
        _ = try await auth.signInWithOAuth(provider: .google, redirectTo: callback,
                                           queryParams: [(name: "prompt", value: "select_account")])
    }
}

/// Le bouton Google, aux couleurs imposées par Google, de la même taille que celui d'Apple.
struct GoogleSignInButton: View {
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: FadioSpacing.xs) {
                Image("google-g")
                    .resizable()
                    .scaledToFit()
                    .frame(width: 18, height: 18)
                    .accessibilityHidden(true)
                Text("signin.google")
                    .font(.system(size: 19, weight: .medium))
                    .foregroundStyle(Color.fadioInk)
            }
            .frame(maxWidth: .infinity, minHeight: 52)
            .background(Color.fadioSurface, in: Capsule())
            .overlay { Capsule().strokeBorder(Color.fadioLine, lineWidth: 1) }
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("signin.google")
    }
}
