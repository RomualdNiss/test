import Foundation

/// Les adresses lues dans Info.plist (remplies depuis Config/*.xcconfig).
struct AppConfig: Equatable {
    let apiBaseURL: URL
    let supabaseURL: URL
    let supabaseAnonKey: String

    enum Problem: Error, Equatable {
        /// Valeurs absentes : Config/Secrets.xcconfig n'est pas rempli.
        case missing([String])
    }

    static func load(from info: [String: Any]) -> Result<AppConfig, Problem> {
        func value(_ key: String) -> String? {
            guard let raw = info[key] as? String else { return nil }
            let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty || trimmed.hasPrefix("$(") ? nil : trimmed
        }
        func url(_ key: String) -> URL? {
            value(key).flatMap(URL.init(string:)).flatMap { $0.scheme == "https" && $0.host != nil ? $0 : nil }
        }

        let api = url("FadioAPIBaseURL")
        let supabase = url("FadioSupabaseURL")
        let key = value("FadioSupabaseAnonKey")
        var missing: [String] = []
        if api == nil { missing.append("API_BASE_URL") }
        if supabase == nil { missing.append("SUPABASE_URL") }
        if key == nil { missing.append("SUPABASE_ANON_KEY") }
        guard let api, let supabase, let key else { return .failure(.missing(missing)) }
        return .success(AppConfig(apiBaseURL: api, supabaseURL: supabase, supabaseAnonKey: key))
    }

    static func fromMainBundle() -> Result<AppConfig, Problem> {
        load(from: Bundle.main.infoDictionary ?? [:])
    }
}

#if DEBUG
extension AppConfig {
    /// Configuration du mode démo : aucune de ces adresses n'est jamais appelée.
    static let demo = AppConfig(apiBaseURL: URL(string: "https://demo.invalid")!,
                                supabaseURL: URL(string: "https://demo.invalid")!,
                                supabaseAnonKey: "demo")
}
#endif
