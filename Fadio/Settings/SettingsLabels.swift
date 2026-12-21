import SwiftUI
import FadioFeatures

// Les textes des valeurs du domaine Réglages (énumérations FadioCore/FadioFeatures → clés du catalogue).

extension MeasurementUnits {
    var settingsTitleKey: LocalizedStringKey {
        switch self {
        case .metric: "settings.units.metric"
        case .imperial: "settings.units.imperial"
        }
    }
}

extension DateFormatPreference {
    var settingsTitleKey: LocalizedStringKey {
        switch self {
        case .dmy: "settings.dateFormat.dmy"
        case .mdy: "settings.dateFormat.mdy"
        case .iso: "settings.dateFormat.iso"
        }
    }
}

extension SocialVisibility {
    var settingsTitleKey: LocalizedStringKey {
        switch self {
        case .friends: "settings.visibility.friends"
        case .private: "settings.visibility.private"
        case .public: "settings.visibility.public"
        }
    }
}

extension Sex {
    var settingsTitleKey: LocalizedStringKey {
        switch self {
        case .female: "sex.female"
        case .male: "sex.male"
        case .other, .unknown: "sex.other"
        }
    }
}

extension GoalType {
    var settingsTitleKey: LocalizedStringKey {
        switch self {
        case .lose: "goal.lose"
        case .maintain: "goal.maintain"
        case .gain: "goal.gain"
        }
    }
}

extension ProfileEditorModel.Issue {
    var settingsMessageKey: LocalizedStringKey {
        switch self {
        case .tooLong: "settings.issue.tooLong"
        case .invalidUsername: "settings.issue.username"
        case .outOfRange: "settings.issue.outOfRange"
        case .unknownTimeZone: "settings.issue.timeZone"
        }
    }
}

extension GoalPlanEditorModel.Issue {
    var settingsMessageKey: LocalizedStringKey {
        switch self {
        case .targetWrongSide: "settings.plan.issue.wrongSide"
        case .outOfRange: "settings.issue.outOfRange"
        case .dateInPast: "settings.plan.issue.dateInPast"
        }
    }
}

extension OpenAIKeyModel.Issue {
    var settingsMessageKey: LocalizedStringKey {
        switch self {
        case .empty: "settings.openai.issue.empty"
        case .containsSpaces: "settings.openai.issue.spaces"
        case .tooShort: "settings.openai.issue.short"
        }
    }
}

extension DataModel.FileIssue {
    var settingsMessageKey: LocalizedStringKey {
        switch self {
        case .empty: "settings.data.issue.empty"
        case .tooLarge: "settings.data.issue.tooLarge"
        case .notJSON: "settings.data.issue.notJSON"
        }
    }
}

extension IntegrationProvider {
    var settingsTitleKey: LocalizedStringKey {
        switch self {
        case .appleHealth: "settings.integrations.appleHealth"
        case .garmin: "settings.integrations.garmin"
        case .myFitnessPal: "settings.integrations.myFitnessPal"
        }
    }
}

/// Un message sous un champ : erreur locale, sinon refus du serveur.
struct SettingsFieldMessage: View {
    let issue: LocalizedStringKey?
    let serverRefused: Bool

    var body: some View {
        if let issue {
            Label { Text(issue) } icon: { Image(systemName: "exclamationmark.circle") }
                .font(.footnote)
                .foregroundStyle(Color.fadioCoralText)
        } else if serverRefused {
            Label { Text("settings.issue.server") } icon: { Image(systemName: "exclamationmark.circle") }
                .font(.footnote)
                .foregroundStyle(Color.fadioCoralText)
        }
    }
}

/// Bandeau « Réseau requis » pour les réglages qui s'enregistrent en ligne.
struct SettingsOnlineOnlyNote: View {
    var body: some View {
        Label("settings.onlineOnly", systemImage: "wifi.slash")
            .font(.footnote)
            .foregroundStyle(.secondary)
    }
}

extension DayKey {
    /// Minuit de ce jour dans un fuseau (pour l'afficher avec les formats de date du système).
    func settingsDate(in timeZone: TimeZone) -> Date {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        return calendar.date(from: DateComponents(year: year, month: month, day: day)) ?? .now
    }
}

// MARK: Refonte (lot Profil) : style commun des écrans Réglages

extension View {
    /// Fond lavande de la DA sous un `Form` : les lignes restent sur des surfaces blanches.
    func settingsFormStyle() -> some View {
        scrollContentBackground(.hidden)
            .background(Color.fadioBackground)
            .tint(Color.fadioViolet)
    }
}

/// Le libellé d'une ligne de réglage : pastille d'icône colorée et titre.
struct SettingsRowLabel: View {
    let title: LocalizedStringKey
    let symbol: String
    let color: Color

    init(_ title: LocalizedStringKey, symbol: String, color: Color = .fadioViolet) {
        self.title = title
        self.symbol = symbol
        self.color = color
    }

    var body: some View {
        Label {
            Text(title)
                .foregroundStyle(Color.fadioInk)
        } icon: {
            FadioIconBadge(systemName: symbol, color: color)
        }
        .frame(minHeight: 44)
    }
}
