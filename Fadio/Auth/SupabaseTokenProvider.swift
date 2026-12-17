import Foundation
import FadioCore
import Supabase

/// Branche le client API sur la session Supabase (rafraîchie par le SDK, gardée au trousseau).
struct SupabaseTokenProvider: AccessTokenProvider {
    let auth: AuthClient

    func accessToken() async -> String? {
        try? await auth.session.accessToken
    }

    func refreshedAccessToken() async -> String? {
        try? await auth.refreshSession().accessToken
    }
}
