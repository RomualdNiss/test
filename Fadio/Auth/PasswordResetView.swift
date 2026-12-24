import SwiftUI
import Supabase

/// « Mot de passe oublié ? » : l'adresse, le code reçu par e-mail, puis le nouveau mot de passe.
struct PasswordResetView: View {
    let initialEmail: String
    /// Le mot de passe est changé et la session ouverte : on entre dans l'app.
    let completed: () async -> Void

    private enum Step { case email, code, password }

    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var step = Step.email
    @State private var email = ""
    @State private var code = ""
    @State private var password = ""
    @State private var isWorking = false
    @State private var message: String?
    @FocusState private var isFocused: Bool

    private var trimmedEmail: String { email.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var digits: String { code.filter { !$0.isWhitespace } }

    private var canContinue: Bool {
        guard !isWorking else { return false }
        switch step {
        case .email: return trimmedEmail.contains("@")
        case .code: return digits.count >= 6
        case .password: return password.count >= 6
        }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: FadioSpacing.m) {
                    explanation
                        .font(.body)
                        .foregroundStyle(Color.fadioInk2)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    field
                        .focused($isFocused)
                        .modifier(SignInFieldStyle())
                    if let message {
                        Text(verbatim: message)
                            .font(.callout.weight(.semibold))
                            .foregroundStyle(Color.fadioInk)
                    }
                    Button {
                        Task { await next() }
                    } label: {
                        if isWorking {
                            ProgressView().tint(.white).accessibilityLabel(Text("state.loading"))
                        } else {
                            Text(buttonTitle)
                        }
                    }
                    .buttonStyle(.fadioPrimary)
                    .disabled(!canContinue)
                    .accessibilityIdentifier("reset.next")
                    if step == .code {
                        Button("signin.reset.resend") { Task { await sendCode() } }
                            .buttonStyle(LiveLinkStyle())
                            .frame(maxWidth: .infinity)
                            .disabled(isWorking)
                    }
                }
                .padding(FadioSpacing.l)
            }
            .scrollDismissesKeyboard(.interactively)
            .background(Color.fadioBackground.ignoresSafeArea())
            .navigationTitle("signin.reset.title")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("action.cancel") { Task { await cancel() } }.disabled(isWorking)
                }
            }
        }
        // Une fois le code accepté, la session est ouverte : on ne referme que par « Annuler », qui la ferme.
        .interactiveDismissDisabled(isWorking || step == .password)
        .onAppear {
            if email.isEmpty { email = initialEmail }
            isFocused = true
        }
        .onChange(of: step) { isFocused = true }
        .onChange(of: message) { _, newValue in
            if let newValue { AccessibilityNotification.Announcement(newValue).post() }
        }
    }

    @ViewBuilder
    private var explanation: some View {
        switch step {
        case .email: Text("signin.reset.email.help")
        case .code: Text("signin.reset.code.help \(trimmedEmail)")
        case .password: Text("signin.reset.password.help")
        }
    }

    @ViewBuilder
    private var field: some View {
        switch step {
        case .email:
            TextField("signin.email", text: $email)
                .textContentType(.emailAddress)
                .keyboardType(.emailAddress)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .accessibilityIdentifier("reset.email")
        case .code:
            TextField("signin.reset.code", text: $code)
                .textContentType(.oneTimeCode)
                .keyboardType(.numberPad)
                .monospacedDigit()
                .accessibilityIdentifier("reset.code")
        case .password:
            SecureField("signin.reset.password", text: $password)
                .textContentType(.newPassword)
                .accessibilityIdentifier("reset.password")
        }
    }

    private var buttonTitle: LocalizedStringKey {
        switch step {
        case .email: return "signin.reset.send"
        case .code: return "action.continue"
        case .password: return "signin.reset.save"
        }
    }

    private func next() async {
        switch step {
        case .email:
            await sendCode()
        case .code:
            await perform {
                _ = try await model.supabase.auth.verifyOTP(email: trimmedEmail, token: digits, type: .recovery)
                step = .password
            }
        case .password:
            await perform {
                _ = try await model.supabase.auth.update(user: UserAttributes(password: password))
                Haptics.success()
                dismiss()
                await completed()
            }
        }
    }

    /// L'adresse de retour dit au modèle d'e-mail que la demande vient de l'app : il écrit un code, pas un lien.
    private func sendCode() async {
        await perform {
            try await model.supabase.auth.resetPasswordForEmail(trimmedEmail, redirectTo: GoogleSignIn.callback)
            let isResend = step == .code
            code = ""
            step = .code
            if isResend { message = String(localized: "signin.reset.resent") }
        }
    }

    private func perform(_ work: () async throws -> Void) async {
        isWorking = true
        message = nil
        defer { isWorking = false }
        do { try await work() } catch { message = SignInProblem.message(for: error) }
    }

    private func cancel() async {
        if step == .password { try? await model.supabase.auth.signOut(scope: .local) }
        dismiss()
    }
}
