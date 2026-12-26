import Foundation
import Observation
import FadioFeatures
import Supabase

/// L'état global : qui est connecté, où en est l'onboarding, et la file d'écritures de l'utilisateur.
@MainActor
@Observable
final class AppModel {
    enum Phase: Equatable {
        case launching
        case signedOut
        case onboarding
        case ready
        /// Impossible de savoir où en est le compte (hors ligne au tout premier lancement, panne…).
        case blocked(String)
    }

    private(set) var phase: Phase = .launching
    private(set) var isOnline = true
    private(set) var pendingCount = 0
    private(set) var failedCount = 0
    /// Les écritures refusées par le serveur, à réessayer ou abandonner.
    private(set) var failedWrites: [FailedWrite] = []
    private(set) var profile: UserProfile? {
        didSet { timeZone.value = profile?.timeZone ?? .current }
    }
    /// Lire, écrire et savoir quel jour on est, pour le compte connecté (nil déconnecté).
    private(set) var context: FadioContext?
    /// Augmente après chaque vidage réussi de la file : les écrans s'en servent pour se recharger.
    private(set) var syncGeneration = 0

    /// La navigation : ici pour que liens profonds, actions rapides et intents Siri puissent l'atteindre.
    let router = AppRouter()
    /// Le modèle de l'app en cours (pour les App Intents, exécutés dans le processus de l'app).
    private(set) static weak var current: AppModel?

    let config: AppConfig
    let supabase: SupabaseClient
    let api: APIClient
    private(set) var queue: OfflineQueue?
    private var queueUserID: String?
    private var cache: FileResponseCache?
    private let timeZone = TimeZoneBox()
    private let network = NetworkMonitor()
    private var started = false
    /// Une seule relance programmée à la fois (429, serveur en panne).
    private var retryTask: Task<Void, Never>?
    private var serverRetryDelay: Double = 30

    /// L'identifiant du compte connecté (nil déconnecté).
    var userID: String? { queueUserID }

    init(config: AppConfig) {
        self.config = config
        supabase = SupabaseClient(supabaseURL: config.supabaseURL, supabaseKey: config.supabaseAnonKey)
        api = APIClient(baseURL: config.apiBaseURL, tokens: SupabaseTokenProvider(auth: supabase.auth))
        Self.current = self
    }

    /// Le jour de l'utilisateur, dans le fuseau de son profil.
    var today: DayKey {
        DayKey(date: .now, timeZone: profile?.timeZone ?? .current)
    }

    #if DEBUG
    /// Mode démo : faux serveur (`DemoServer`), écritures enregistrées mais jamais envoyées.
    /// `onboarding` : l'inscription d'une personne dont on ne sait encore rien.
    func startDemo(onboarding: Bool = false) {
        let zone = TimeZone(identifier: "Europe/Paris") ?? .current
        profile = onboarding ? nil : DemoServer.profile()
        isDemo = true
        context = DemoServer.context(now: .now, timeZone: zone, writer: RecordingWriter())
        started = true
        phase = onboarding ? .onboarding : .ready
    }
    #endif

    /// Vrai en mode démo (aucun compte : les domaines ne lancent pas de synchro).
    private(set) var isDemo = false

    func start() async {
        guard !started else { return }
        started = true
        network.start { [weak self] online in
            Task { @MainActor in await self?.networkChanged(online: online) }
        }
        Task { [weak self] in
            guard let self else { return }
            for await change in self.supabase.auth.authStateChanges where change.event == .signedOut {
                self.didSignOut()
            }
        }
        await route()
    }

    /// Décide quel écran montrer, selon la session et l'onboarding.
    func route() async {
        guard let session = try? await supabase.auth.session else {
            didSignOut()
            return
        }
        prepareQueue(for: session.user.id.uuidString)
        SignInMemory.hasSignedIn = true
        do {
            let status: OnboardingStatus = try await api.send(Endpoints.onboardingStatus())
            OnboardingMemory.setCompleted(status.completed, for: session.user.id.uuidString)
            await reloadProfile()
            phase = status.completed ? .ready : .onboarding
            await flush()
        } catch let error as APIError where error.isTemporary {
            // Hors ligne : on garde ce qu'on savait au dernier lancement, profil (et donc fuseau) compris.
            await reloadProfile()
            phase = OnboardingMemory.isCompleted(for: session.user.id.uuidString) ? .ready : .blocked(error.userMessage)
        } catch let error as APIError where error.kind == .unauthorized || error.kind == .notSignedIn {
            didSignOut()
        } catch {
            phase = .blocked((error as? APIError)?.userMessage ?? String(localized: "error.generic"))
        }
    }

    func onboardingFinished() async {
        if let id = queueUserID { OnboardingMemory.setCompleted(true, for: id) }
        await reloadProfile()
        phase = .ready
    }

    // MARK: Écritures

    /// Met un geste dans la file (enregistré sur disque), puis tente l'envoi sans l'attendre.
    @discardableResult
    func enqueue(_ request: APIRequest, label: String?, produces: PendingWrite.Produces? = nil) async throws -> PendingWrite {
        guard let queue else { throw APIError(kind: .notSignedIn) }
        let write = try await queue.enqueue(request, label: label, produces: produces)
        await refreshQueueCounts()
        Task { await self.flush() }
        return write
    }

    func pendingWriteIDs() async -> Set<UUID> {
        guard let queue else { return [] }
        return Set(await queue.pending.map(\.id))
    }

    func flush() async {
        guard let queue else { return }
        let outcome = await queue.flush()
        await refreshQueueCounts()
        switch outcome {
        case .drained:
            serverRetryDelay = 30
            syncGeneration += 1
        case .rateLimited(let retryAfter):
            scheduleRetry(after: max(retryAfter ?? 30, 5))
        case .serverUnavailable:
            // Panne du serveur : on réessaie de plus en plus espacé (30 s → 5 min).
            scheduleRetry(after: serverRetryDelay)
            serverRetryDelay = min(serverRetryDelay * 2, 300)
        case .offline, .signedOut, .alreadyRunning:
            break
        }
    }

    private func scheduleRetry(after seconds: Double) {
        retryTask?.cancel()
        retryTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(seconds))
            guard !Task.isCancelled else { return }
            await self?.flush()
        }
    }

    func refreshQueueCounts() async {
        guard let queue else { return }
        pendingCount = await queue.pending.count
        failedWrites = await queue.failed
        failedCount = failedWrites.count
    }

    func retryFailed(_ id: UUID) async {
        await queue?.retryFailed(id)
        await flush()
    }

    /// Des données ont changé sur le serveur sans passer par la file (synchro Santé) : les écrans se rechargent.
    func remoteDataChanged() {
        syncGeneration += 1
    }

    func discardFailed(_ id: UUID) async {
        await queue?.discardFailed(id)
        await refreshQueueCounts()
        syncGeneration += 1
    }

    /// Recharge le profil (après un changement de fuseau, d'objectif, de photo…). Hors ligne, la dernière
    /// version connue (cache du compte) sert, pour que « aujourd'hui » reste dans le bon fuseau.
    func reloadProfile() async {
        if let context, let fresh: Fresh<UserProfile> = try? await context.reader.fetch(Endpoints.me()) {
            profile = fresh.value
        } else if let fresh: UserProfile = try? await api.send(Endpoints.me()) {
            profile = fresh
        }
    }

    // MARK: Compte

    /// Se déconnecter efface aussi les lectures gardées pour ce compte (rien ne reste lisible sur l'iPhone) ;
    /// la file reste, pour que les gestes non envoyés partent à la prochaine connexion.
    func signOut() async {
        await RemotePushCenter.shared.unregister(model: self)
        ReminderCenter.shared.clear()
        cache?.removeAll()
        try? await supabase.auth.signOut()
        didSignOut()
    }

    /// Supprime le compte côté serveur, puis efface tout ce que l'iPhone garde de lui.
    func deleteAccount() async throws {
        _ = try await api.send(Endpoints.deleteAccount())
        if let id = queueUserID {
            Self.forgetLocalData(of: id)
        }
        cache?.removeAll()
        await signOut()
    }

    // MARK: Privé

    private func didSignOut() {
        retryTask?.cancel()
        retryTask = nil
        queue = nil
        queueUserID = nil
        cache = nil
        context = nil
        profile = nil
        pendingCount = 0
        failedCount = 0
        failedWrites = []
        ReminderCenter.shared.clear()
        router.endWorkout()
        router.dismissSheet()
        router.dismissFullScreen()
        router.tab = .today
        phase = .signedOut
    }

    private func networkChanged(online: Bool) async {
        let cameBack = online && !isOnline
        isOnline = online
        if cameBack { await flush() }
    }

    /// Une file par compte : les écritures d'un utilisateur ne partent jamais sous le jeton d'un autre.
    private func prepareQueue(for userID: String) {
        guard queueUserID != userID else { return }
        queue = try? OfflineQueue(store: FileQueueStore(url: Self.queueURL(for: userID)), sender: api)
        queueUserID = userID
        let cache = FileResponseCache(directory: Self.folder.appending(path: "cache-\(userID)", directoryHint: .isDirectory))
        self.cache = cache
        let zone = timeZone
        context = FadioContext(reader: CachingReader(sender: api, cache: cache),
                               writer: AppWriter(model: self),
                               timeZone: { zone.value })
    }

    /// Efface tout ce que l'iPhone garde d'un compte supprimé : file, cache, séance en cours,
    /// mémoires locales (tout fichier ou réglage dont le nom porte son identifiant).
    private static func forgetLocalData(of userID: String) {
        let files = FileManager.default
        if let names = try? files.contentsOfDirectory(atPath: folder.path) {
            for name in names where name.contains(userID) {
                try? files.removeItem(at: folder.appending(path: name))
            }
        }
        let defaults = UserDefaults.standard
        for key in defaults.dictionaryRepresentation().keys where key.contains(userID) {
            defaults.removeObject(forKey: key)
        }
        OnboardingMemory.forget(userID)
    }

    private static var folder: URL {
        URL.applicationSupportDirectory.appending(path: "Fadio", directoryHint: .isDirectory)
    }

    private static func queueURL(for userID: String) -> URL {
        folder.appending(path: "queue-\(userID).json")
    }
}

/// Se souvient, par compte, que l'onboarding est fait : utile pour ouvrir l'app hors ligne.
enum OnboardingMemory {
    private static func key(_ userID: String) -> String { "onboardingCompleted-\(userID)" }
    static func isCompleted(for userID: String) -> Bool { UserDefaults.standard.bool(forKey: key(userID)) }
    static func setCompleted(_ value: Bool, for userID: String) { UserDefaults.standard.set(value, forKey: key(userID)) }
    static func forget(_ userID: String) { UserDefaults.standard.removeObject(forKey: key(userID)) }
}
