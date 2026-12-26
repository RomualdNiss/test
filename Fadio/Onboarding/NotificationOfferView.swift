import SwiftUI
import UserNotifications
import FadioFeatures

/// Après Santé et avant l'accueil : propose les notifications, une seule fois par compte sur cet iPhone.
/// Sans cette question, personne n'était prévenu d'une demande d'ami ou d'une réaction.
struct NotificationOfferGate<Content: View>: View {
    private enum Step { case checking, offer, done }

    @State private var step: Step
    private let app: AppModel
    private let content: Content

    init(app: AppModel, @ViewBuilder content: () -> Content) {
        self.app = app
        self.content = content()
        _step = State(initialValue: NotificationOfferMemory.mayOffer(app) ? .checking : .done)
    }

    var body: some View {
        switch step {
        case .checking:
            Color.fadioBackground.ignoresSafeArea()
                .task {
                    let status = await UNUserNotificationCenter.current().notificationSettings().authorizationStatus
                    // iOS ne pose la question qu'une fois : déjà répondu, il n'y a rien à proposer.
                    step = status == .notDetermined ? .offer : .done
                }
        case .offer:
            NotificationOfferView {
                withAnimation(.default) { step = .done }
            }
            .fontDesign(.rounded)
            .transition(.opacity)
        case .done:
            content
        }
    }
}

/// Se souvient, par compte, que la question a été posée.
@MainActor
enum NotificationOfferMemory {
    /// L'identifiant du compte est dans la clé : effacer le compte l'oublie aussi.
    private static func key(_ userID: String) -> String { "notificationsOffered-\(userID)" }

    static func mayOffer(_ app: AppModel) -> Bool {
        guard !app.isDemo, let userID = app.userID else { return false }
        return !UserDefaults.standard.bool(forKey: key(userID))
    }

    static func setOffered(_ userID: String?) {
        if let userID { UserDefaults.standard.set(true, forKey: key(userID)) }
    }
}

private struct NotificationOfferView: View {
    let onDone: () -> Void
    @Environment(AppModel.self) private var app
    @State private var friends = true
    @State private var reminders = true
    @State private var isAsking = false
    @ScaledMetric(relativeTo: .largeTitle) private var mascotSize: CGFloat = 150

    var body: some View {
        ScrollView {
            VStack(spacing: FadioSpacing.m) {
                MascotView(pose: .hello, size: min(mascotSize, 200))
                    .padding(.top, FadioSpacing.xl)
                Text("onboarding.notifications.title")
                    .font(.largeTitle.weight(.black))
                    .foregroundStyle(Color.fadioInk)
                    .multilineTextAlignment(.center)
                    .accessibilityAddTraits(.isHeader)
                Text("onboarding.notifications.body")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(Color.fadioInk2)
                    .multilineTextAlignment(.center)
                FadioCard {
                    choice("onboarding.notifications.friends", detail: "onboarding.notifications.friends.detail",
                           symbol: "person.2.fill", isOn: $friends)
                    Divider().overlay(Color.fadioLine)
                    choice("onboarding.notifications.reminders", detail: "onboarding.notifications.reminders.detail",
                           symbol: "bell.fill", isOn: $reminders)
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.horizontal, FadioSpacing.l)
            .padding(.bottom, FadioSpacing.m)
        }
        .scrollBounceBehavior(.basedOnSize)
        .background(Color.fadioBackground.ignoresSafeArea())
        .safeAreaInset(edge: .bottom) {
            VStack(spacing: FadioSpacing.xs) {
                Button("onboarding.notifications.allow") { Task { await allow() } }
                    .buttonStyle(.fadioPrimary)
                    .disabled(isAsking || !(friends || reminders))
                    .accessibilityIdentifier("onboarding.notifications.allow")
                Button("onboarding.notifications.later", action: finish)
                    .buttonStyle(.fadioSecondaryWide)
                    .disabled(isAsking)
                    .accessibilityIdentifier("onboarding.notifications.later")
            }
            .padding(.horizontal, FadioSpacing.l)
            .padding(.vertical, FadioSpacing.xs)
            .background(Color.fadioBackground)
        }
    }

    private func choice(_ title: LocalizedStringKey, detail: LocalizedStringKey, symbol: String, isOn: Binding<Bool>) -> some View {
        Toggle(isOn: isOn) {
            HStack(spacing: FadioSpacing.s) {
                FadioIconBadge(systemName: symbol, color: .fadioViolet, size: 32)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.headline)
                        .foregroundStyle(Color.fadioInk)
                    Text(detail)
                        .font(.footnote)
                        .foregroundStyle(Color.fadioInk2)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .tint(Color.fadioViolet)
        .disabled(isAsking)
    }

    /// Les choix d'abord : l'inscription au serveur, juste après l'accord, les lit.
    private func allow() async {
        guard !isAsking else { return }
        isAsking = true
        if let account = app.userID {
            let device = DeviceProfileModel(store: UserDefaultsDeviceProfileStore(userID: account))
            var settings = device.reminders
            settings.choose(friends: friends, reminders: reminders)
            device.update(reminders: settings)
        }
        await ReminderCenter.shared.askPermission(model: app)
        finish()
    }

    private func finish() {
        NotificationOfferMemory.setOffered(app.userID)
        onDone()
    }
}
