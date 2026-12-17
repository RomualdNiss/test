import AuthenticationServices
import SwiftUI
import Supabase

/// Connexion : Apple en un geste, ou e-mail et mot de passe.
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

    var body: some View {
        ScrollView {
            VStack(spacing: 24) {
                VStack(spacing: 8) {
                    Text("signin.title")
                        .font(.largeTitle.bold())
                        .foregroundStyle(Color("Ink"))
                    Text("signin.subtitle")
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
                .padding(.top, 48)

                SignInWithAppleButton(.continue) { request in
                    nonce = AppleNonce()
                    request.requestedScopes = [.email, .fullName]
                    request.nonce = nonce.sha256
                } onCompletion: { result in
                    Task { await handleApple(result) }
                }
                .signInWithAppleButtonStyle(.black)
                .frame(height: 52)
                .accessibilityIdentifier("signin.apple")

                HStack {
                    VStack { Divider() }
                    Text("signin.or").font(.footnote).foregroundStyle(.secondary)
                    VStack { Divider() }
                }

                VStack(spacing: 12) {
                    TextField("signin.email", text: $email)
                        .textContentType(.emailAddress)
                        .keyboardType(.emailAddress)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    SecureField("signin.password", text: $password)
                        .textContentType(isCreatingAccount ? .newPassword : .password)
                }
                .textFieldStyle(.roundedBorder)
                .controlSize(.large)

                Button {
                    Task { await submit() }
                } label: {
                    Group {
                        if isWorking {
                            ProgressView()
                        } else if isCreatingAccount {
                            Text("signin.createAccount")
                        } else {
                            Text("signin.submit")
                        }
                    }
                    .frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .disabled(!canSubmit)

                Button(isCreatingAccount ? LocalizedStringKey("signin.switchToSignIn") : LocalizedStringKey("signin.switchToCreate")) {
                    isCreatingAccount.toggle()
                    message = nil
                }
                .frame(minHeight: 44)

                if let message {
                    Text(verbatim: message)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
            }
            .padding(24)
        }
        .background(Color("Background"))
        .onChange(of: message) { _, newValue in
            // VoiceOver annonce l'échec : sinon rien ne signale que le bouton n'a rien fait.
            if let newValue { AccessibilityNotification.Announcement(newValue).post() }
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
