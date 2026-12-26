import AuthenticationServices
import SwiftUI
import Supabase

/// Connexion : Apple ou Google en un geste, ou e-mail et mot de passe. En-tête violet de la marque, mascotte « Hello ».
/// Un iPhone qui n'a jamais été connecté arrive sur « Crée ton compte » ; les autres, sur la connexion.
struct SignInView: View {
    @Environment(AppModel.self) private var model
    @State private var email = ""
    @State private var password = ""
    @State private var isCreatingAccount = !SignInMemory.hasSignedIn
    /// Le compte est créé, il manque la confirmation par e-mail.
    @State private var awaitsConfirmation = false
    @State private var isWorking = false
    @State private var message: String?
    @State private var nonce = AppleNonce()
    @State private var showsGoogle = false
    @State private var showsReset = false

    private var canSubmit: Bool {
        email.contains("@") && password.count >= 6 && !isWorking
    }

    @Environment(\.colorScheme) private var colorScheme
    @ScaledMetric(relativeTo: .largeTitle) private var mascotSize: CGFloat = 150

    var body: some View {
        if awaitsConfirmation {
            CheckMailView(email: email, password: password) { awaitsConfirmation = false }
        } else {
            form
        }
    }

    private var form: some View {
        ScrollView {
            VStack(spacing: FadioSpacing.l) {
                hero

                VStack(spacing: FadioSpacing.m) {
                    SignInWithAppleButton(.continue) { request in
                        nonce = AppleNonce()
                        request.requestedScopes = [.email, .fullName]
                        request.nonce = nonce.sha256
                    } onCompletion: { result in
                        Task { await handleApple(result) }
                    }
                    .signInWithAppleButtonStyle(colorScheme == .dark ? .white : .black)
                    .frame(height: 52)
                    .clipShape(Capsule())
                    .accessibilityIdentifier("signin.apple")
                    .disabled(isWorking)

                    if showsGoogle {
                        GoogleSignInButton { Task { await signInWithGoogle() } }
                            .disabled(isWorking)
                    }

                    HStack(spacing: FadioSpacing.s) {
                        Rectangle().fill(Color.fadioLine).frame(height: 1)
                        Text("signin.or")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(.fadioInk2)
                        Rectangle().fill(Color.fadioLine).frame(height: 1)
                    }
                    .accessibilityElement(children: .combine)

                    VStack(spacing: FadioSpacing.s) {
                        TextField("signin.email", text: $email)
                            .textContentType(.emailAddress)
                            .keyboardType(.emailAddress)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .modifier(SignInFieldStyle())
                        SecureField("signin.password", text: $password)
                            .textContentType(isCreatingAccount ? .newPassword : .password)
                            .modifier(SignInFieldStyle())
                        if isCreatingAccount {
                            Text("signin.password.rule")
                                .font(.footnote.weight(.semibold))
                                .foregroundStyle(password.isEmpty || password.count >= 6 ? Color.fadioInk2 : Color.fadioCoralText)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }

                    Button {
                        Task { await submit() }
                    } label: {
                        Group {
                            if isWorking {
                                ProgressView()
                                    .tint(.white)
                                    .accessibilityLabel(Text("state.loading"))
                            } else if isCreatingAccount {
                                Text("signin.createAccount")
                            } else {
                                Text("signin.submit")
                            }
                        }
                    }
                    .buttonStyle(.fadioPrimary)
                    .disabled(!canSubmit)

                    if !isCreatingAccount {
                        Button("signin.forgot") {
                            message = nil
                            showsReset = true
                        }
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(.fadioVioletText)
                        .frame(minHeight: 44)
                        .accessibilityIdentifier("signin.forgot")
                    }

                    if let message {
                        Text(verbatim: message)
                            .font(.callout.weight(.semibold))
                            .foregroundStyle(.fadioInk2)
                            .multilineTextAlignment(.center)
                    }

                    Button(isCreatingAccount ? LocalizedStringKey("signin.switchToSignIn") : LocalizedStringKey("signin.switchToCreate")) {
                        isCreatingAccount.toggle()
                        message = nil
                    }
                    .buttonStyle(.fadioSecondaryWide)
                    .disabled(isWorking)
                    .accessibilityIdentifier("signin.switch")
                }
                .padding(.horizontal, FadioSpacing.xl)
            }
            .padding(.bottom, FadioSpacing.xxl)
        }
        .scrollDismissesKeyboard(.interactively)
        .background(Color.fadioBackground)
        .task { showsGoogle = await GoogleSignIn.isAvailable(model.config) }
        .sheet(isPresented: $showsReset) {
            PasswordResetView(initialEmail: email) { await model.route() }
        }
        .onChange(of: message) { _, newValue in
            // VoiceOver annonce l'échec : sinon rien ne signale que le bouton n'a rien fait.
            if let newValue { AccessibilityNotification.Announcement(newValue).post() }
        }
    }

    /// L'en-tête : violet de la marque, logo, mascotte « Hello », titre et promesse.
    private var hero: some View {
        VStack(spacing: FadioSpacing.s) {
            HStack {
                FadioLogoMark(size: 34, nameColor: .white)
                Spacer()
            }
            MascotView(pose: .hello, size: min(mascotSize, 200))
            Text(isCreatingAccount ? LocalizedStringKey("signin.create.title") : "signin.title")
                .font(.largeTitle.weight(.black))
                .foregroundStyle(.white)
                .multilineTextAlignment(.center)
                .accessibilityAddTraits(.isHeader)
            Text(isCreatingAccount ? LocalizedStringKey("signin.create.subtitle") : "signin.subtitle")
                .font(.body.weight(.semibold))
                .foregroundStyle(Color.white.opacity(0.9))
                .multilineTextAlignment(.center)
        }
        .padding(.horizontal, FadioSpacing.xl)
        .padding(.top, FadioSpacing.xl)
        .padding(.bottom, FadioSpacing.xl)
        .frame(maxWidth: .infinity)
        .background {
            UnevenRoundedRectangle(bottomLeadingRadius: FadioRadius.hero, bottomTrailingRadius: FadioRadius.hero, style: .continuous)
                .fill(Color.fadioVioletFill)
                .ignoresSafeArea(edges: .top)
        }
    }

    private func submit() async {
        isWorking = true
        // Le clavier ajoute volontiers une espace après une adresse proposée.
        email = email.trimmingCharacters(in: .whitespacesAndNewlines)
        message = nil
        defer { isWorking = false }
        do {
            if isCreatingAccount {
                let response = try await model.supabase.auth.signUp(email: email, password: password)
                if response.session == nil {
                    // Adresse déjà inscrite : le serveur ne renvoie pas d'erreur, seulement un compte sans identité.
                    let exists = response.user.identities?.isEmpty == true
                    if exists {
                        message = String(localized: "signin.error.exists")
                    } else {
                        awaitsConfirmation = true
                    }
                    return
                }
            } else {
                _ = try await model.supabase.auth.signIn(email: email, password: password)
            }
            await model.route()
        } catch {
            message = SignInProblem.message(for: error)
        }
    }

    private func signInWithGoogle() async {
        isWorking = true
        message = nil
        defer { isWorking = false }
        do {
            try await GoogleSignIn.signIn(model.supabase.auth)
            await model.route()
        } catch {
            message = SignInProblem.message(for: error)
        }
    }

    private func handleApple(_ result: Result<ASAuthorization, Error>) async {
        switch result {
        case .success(let authorization):
            guard let credential = authorization.credential as? ASAuthorizationAppleIDCredential,
                  let tokenData = credential.identityToken,
                  let idToken = String(data: tokenData, encoding: .utf8) else {
                message = String(localized: "signin.error.appleEmpty")
                return
            }
            // Apple ne donne le prénom qu'à la toute première connexion : on le garde pour l'inscription.
            if let name = credential.fullName?.givenName, !name.isEmpty { AppleGivenName.value = name }
            isWorking = true
            message = nil
            defer { isWorking = false }
            do {
                _ = try await model.supabase.auth.signInWithIdToken(
                    credentials: OpenIDConnectCredentials(provider: .apple, idToken: idToken, nonce: nonce.raw)
                )
                await model.route()
            } catch {
                message = SignInProblem.message(for: error)
            }
        case .failure(let error):
            message = SignInProblem.message(for: error)
        }
    }
}

/// Cet iPhone a-t-il déjà ouvert un compte ? Aucune donnée personnelle, juste oui ou non.
enum SignInMemory {
    private static let key = "hasSignedIn"
    static var hasSignedIn: Bool {
        get { UserDefaults.standard.bool(forKey: key) }
        set { UserDefaults.standard.set(newValue, forKey: key) }
    }
}

/// « Regarde ta boîte mail » : le compte est créé, il reste à confirmer l'adresse.
private struct CheckMailView: View {
    let email: String
    let password: String
    let onBack: () -> Void
    @Environment(AppModel.self) private var model
    @State private var isWorking = false
    @State private var message: String?
    @ScaledMetric(relativeTo: .largeTitle) private var mascotSize: CGFloat = 150

    var body: some View {
        ScrollView {
            VStack(spacing: FadioSpacing.m) {
                MascotView(pose: .letsgo, size: min(mascotSize, 200))
                    .padding(.top, FadioSpacing.xxl)
                Text("signin.mail.title")
                    .font(.largeTitle.weight(.black))
                    .foregroundStyle(.fadioInk)
                    .multilineTextAlignment(.center)
                    .accessibilityAddTraits(.isHeader)
                Text("signin.mail.body \(email)")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(.fadioInk2)
                    .multilineTextAlignment(.center)
                Text("signin.mail.spam")
                    .font(.footnote)
                    .foregroundStyle(.fadioInk2)
                    .multilineTextAlignment(.center)
                if let message {
                    Text(verbatim: message)
                        .font(.callout.weight(.semibold))
                        .foregroundStyle(.fadioInk)
                        .multilineTextAlignment(.center)
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.horizontal, FadioSpacing.l)
        }
        .scrollBounceBehavior(.basedOnSize)
        .background(Color.fadioBackground.ignoresSafeArea())
        .safeAreaInset(edge: .bottom) {
            VStack(spacing: FadioSpacing.xs) {
                Button {
                    Task { await run { try await openAccount() } }
                } label: {
                    if isWorking {
                        ProgressView().tint(.white).accessibilityLabel(Text("state.loading"))
                    } else {
                        Text("signin.mail.confirmed")
                    }
                }
                .buttonStyle(.fadioPrimary)
                Button("signin.mail.resend") { Task { await run { try await resend() } } }
                    .buttonStyle(.fadioSecondaryWide)
                Button("signin.mail.change", action: onBack)
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(.fadioVioletText)
                    .frame(minHeight: 44)
            }
            .disabled(isWorking)
            .padding(.horizontal, FadioSpacing.l)
            .padding(.vertical, FadioSpacing.xs)
            .background(Color.fadioBackground)
        }
        .onChange(of: message) { _, newValue in
            if let newValue { AccessibilityNotification.Announcement(newValue).post() }
        }
    }

    private func openAccount() async throws {
        _ = try await model.supabase.auth.signIn(email: email, password: password)
        await model.route()
    }

    private func resend() async throws {
        try await model.supabase.auth.resend(email: email, type: .signup)
        message = String(localized: "signin.mail.resent")
    }

    private func run(_ action: () async throws -> Void) async {
        guard !isWorking else { return }
        isWorking = true
        message = nil
        defer { isWorking = false }
        do {
            try await action()
        } catch {
            message = SignInProblem.message(for: error)
        }
    }
}

/// Champ de connexion : surface blanche, coins de 12, 52 pt de haut.
struct SignInFieldStyle: ViewModifier {
    func body(content: Content) -> some View {
        content
            .font(.body.weight(.medium))
            .foregroundStyle(.fadioInk)
            .padding(.horizontal, FadioSpacing.m)
            .frame(minHeight: 52)
            .background(Color.fadioSurface, in: RoundedRectangle(cornerRadius: FadioRadius.control, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: FadioRadius.control, style: .continuous)
                    .strokeBorder(Color.fadioLine, lineWidth: 1)
            }
    }
}
