import AuthenticationServices
import SwiftUI
import Supabase

/// Connexion : Apple en un geste, ou e-mail et mot de passe. En-tête au dégradé de la marque, mascotte « Hello ».
struct SignInView: View {
    @Environment(AppModel.self) private var model
    @State private var email = ""
    @State private var password = ""
    @State private var isCreatingAccount = false
    @State private var isWorking = false
    @State private var message: String?
    @State private var nonce = AppleNonce()

    private var canSubmit: Bool {
        email.contains("@") && password.count >= 6 && !isWorking
    }

    @Environment(\.colorScheme) private var colorScheme
    @ScaledMetric(relativeTo: .largeTitle) private var mascotSize: CGFloat = 150

    var body: some View {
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

                    Button(isCreatingAccount ? LocalizedStringKey("signin.switchToSignIn") : LocalizedStringKey("signin.switchToCreate")) {
                        isCreatingAccount.toggle()
                        message = nil
                    }
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(.fadioVioletText)
                    .frame(minHeight: 44)

                    if let message {
                        Text(verbatim: message)
                            .font(.callout.weight(.semibold))
                            .foregroundStyle(.fadioInk2)
                            .multilineTextAlignment(.center)
                    }
                }
                .padding(.horizontal, FadioSpacing.xl)
            }
            .padding(.bottom, FadioSpacing.xxl)
        }
        .scrollDismissesKeyboard(.interactively)
        .background(Color.fadioBackground)
        .onChange(of: message) { _, newValue in
            // VoiceOver annonce l'échec : sinon rien ne signale que le bouton n'a rien fait.
            if let newValue { AccessibilityNotification.Announcement(newValue).post() }
        }
    }

    /// L'en-tête : dégradé de la marque, logo, mascotte « Hello », titre et promesse.
    private var hero: some View {
        VStack(spacing: FadioSpacing.s) {
            HStack {
                FadioLogoMark(size: 34, nameColor: .white)
                Spacer()
            }
            MascotView(pose: .hello, size: min(mascotSize, 200))
            Text("signin.title")
                .font(.largeTitle.weight(.black))
                .foregroundStyle(.white)
                .multilineTextAlignment(.center)
                .accessibilityAddTraits(.isHeader)
            Text("signin.subtitle")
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
                .fill(LinearGradient.fadio)
                .ignoresSafeArea(edges: .top)
        }
    }

    private func submit() async {
        isWorking = true
        message = nil
        defer { isWorking = false }
        do {
            if isCreatingAccount {
                let response = try await model.supabase.auth.signUp(email: email, password: password)
                if response.session == nil {
                    message = String(localized: "signin.checkEmail")
                    return
                }
            } else {
                _ = try await model.supabase.auth.signIn(email: email, password: password)
            }
            await model.route()
        } catch {
            message = Self.message(for: error)
        }
    }

    /// Hors ligne n'est pas « identifiants refusés » : on le dit.
    private static func message(for error: Error) -> String {
        if error is URLError { return String(localized: "error.offline") }
        return String(localized: "signin.failed")
    }

    private func handleApple(_ result: Result<ASAuthorization, Error>) async {
        switch result {
        case .success(let authorization):
            guard let credential = authorization.credential as? ASAuthorizationAppleIDCredential,
                  let tokenData = credential.identityToken,
                  let idToken = String(data: tokenData, encoding: .utf8) else {
                message = String(localized: "signin.failed")
                return
            }
            isWorking = true
            defer { isWorking = false }
            do {
                _ = try await model.supabase.auth.signInWithIdToken(
                    credentials: OpenIDConnectCredentials(provider: .apple, idToken: idToken, nonce: nonce.raw)
                )
                await model.route()
            } catch {
                message = Self.message(for: error)
            }
        case .failure(let error):
            if (error as? ASAuthorizationError)?.code != .canceled {
                message = String(localized: "signin.failed")
            }
        }
    }
}

/// Champ de connexion : surface blanche, coins de 12, 52 pt de haut.
private struct SignInFieldStyle: ViewModifier {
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
