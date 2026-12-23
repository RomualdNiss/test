import SwiftUI
import FadioFeatures

/// Mon profil : identité, corps, visibilité, fuseau. Enregistré en ligne (erreurs du serveur sous le champ).
struct ProfileEditView: View {
    @Environment(AppModel.self) private var app
    @State private var model: ProfileEditorModel?

    var body: some View {
        Group {
            if let model {
                ProfileForm(model: model)
            } else if app.profile == nil {
                ContentUnavailableView("settings.profile.unavailable", systemImage: "person.crop.circle.badge.questionmark")
            } else {
                LoadingStateView()
            }
        }
        .settingsFormStyle()
        .navigationTitle(Text("settings.profile.title"))
        .navigationBarTitleDisplayMode(.inline)
        .task {
            if model == nil, let profile = app.profile { model = ProfileEditorModel(profile: profile) }
        }
    }
}

private struct ProfileForm: View {
    @Environment(AppModel.self) private var app
    @Environment(\.fadioContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Bindable var model: ProfileEditorModel
    @State private var saved = false
    @State private var showsPhoto = false

    private typealias Field = ProfileEditorModel.Field

    var body: some View {
        Form {
            photoSection
            identitySection
            bodySection
            Section {
                Picker("settings.profile.visibility", selection: $model.form.socialVisibility) {
                    if model.form.socialVisibility == nil {
                        Text("settings.profile.notSet").tag(SocialVisibility?.none)
                    }
                    ForEach(SocialVisibility.allCases, id: \.self) { visibility in
                        Text(visibility.settingsTitleKey).tag(SocialVisibility?.some(visibility))
                    }
                }
                message(.socialVisibility)
                NavigationLink {
                    TimeZonePicker(selection: $model.form.timezone)
                } label: {
                    LabeledContent("settings.profile.timeZone") {
                        Text(verbatim: TimeZonePicker.name(for: model.form.timezone))
                    }
                }
                message(.timezone)
            } header: {
                Text("settings.profile.section.privacy")
            } footer: {
                Text("settings.profile.timeZone.footer")
            }
            .listRowBackground(Color.fadioSurface)
            if !app.isOnline {
                Section { SettingsOnlineOnlyNote() }
                .listRowBackground(Color.fadioSurface)
            }
            if let error = model.serverErrors.error, model.serverErrors.byField.isEmpty {
                Section {
                    Text(verbatim: error.userMessage).foregroundStyle(Color.fadioCoralText)
                }
                .listRowBackground(Color.fadioSurface)
            }
            if saved && !model.hasChanges {
                Section {
                    Label(model.planRefreshed ? LocalizedStringKey("settings.profile.saved.plan") : "settings.profile.saved",
                          systemImage: "checkmark.circle.fill")
                        .foregroundStyle(Color.fadioSuccessText)
                }
                .listRowBackground(Color.fadioSurface)
            }
        }
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                if model.isSaving {
                    ProgressView()
                } else {
                    Button("settings.save") { Task { await save() } }
                        .disabled(!model.canSave || !app.isOnline)
                }
            }
            if model.hasChanges {
                ToolbarItem(placement: .bottomBar) {
                    Button("settings.profile.revert") { model.revert() }
                }
            }
        }
    }

    private func save() async {
        guard await model.save(using: context.reader) == .saved else { return }
        saved = true
        await app.reloadProfile()
        await app.flush()
    }

    // MARK: Sections

    private var photoSection: some View {
        Section {
            Button {
                showsPhoto = true
            } label: {
                HStack(spacing: FadioSpacing.s) {
                    UserAvatar(person: app.youMe, size: 56, style: .brand)
                    Text("you.photo.title")
                        .foregroundStyle(Color.fadioInk)
                    Spacer(minLength: FadioSpacing.xs)
                    Image(systemName: "chevron.right")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(Color.fadioInk3)
                        .accessibilityHidden(true)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHint(Text("you.photo.hint"))
            .sheet(isPresented: $showsPhoto) { ProfilePhotoSheet().fontDesign(.rounded) }
        }
        .listRowBackground(Color.fadioSurface)
    }

    private var identitySection: some View {
        Section("settings.profile.section.identity") {
            TextField("settings.profile.displayName", text: $model.form.displayName)
                .textContentType(.nickname)
            message(.displayName)
            TextField("settings.profile.firstName", text: $model.form.firstName)
                .textContentType(.givenName)
            message(.firstName)
            TextField("settings.profile.lastName", text: $model.form.lastName)
                .textContentType(.familyName)
            message(.lastName)
            TextField("settings.profile.username", text: $model.form.username)
                .textContentType(.username)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
            message(.username)
            TextField("settings.profile.bio", text: $model.form.bio, axis: .vertical)
                .lineLimit(2...6)
            message(.bio)
        }
        .listRowBackground(Color.fadioSurface)
    }

    private var bodySection: some View {
        Section {
            Picker("onboarding.body.sex", selection: $model.form.sex) {
                Text("onboarding.body.sex.choose").tag(Sex?.none)
                ForEach([Sex.female, .male, .other], id: \.self) { sex in
                    Text(sex.settingsTitleKey).tag(Sex?.some(sex))
                }
            }
            if model.form.birthDate != nil {
                DatePicker("onboarding.body.birthDate", selection: birthDateBinding, in: birthDateRange, displayedComponents: .date)
            } else {
                Button("settings.profile.addBirthDate") {
                    model.form.birthDate = DayKey(date: Calendar.current.date(byAdding: .year, value: -30, to: .now) ?? .now,
                                                  timeZone: context.timeZone())
                }
                .frame(minHeight: 44)
            }
            numberField("onboarding.body.height", value: $model.form.heightCm, unit: "settings.unit.cm", field: .heightCm)
            if model.weightFollowsJournal {
                LabeledContent("onboarding.body.weight") {
                    // Pas encore de pesée dans le journal : « — », jamais « 0 kg ».
                    Text(verbatim: MeasuredValues.present(model.form.currentWeightKg).map(Format.kg) ?? "—")
                }
                Text("settings.profile.weightFromJournal")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            } else {
                numberField("onboarding.body.weight", value: $model.form.currentWeightKg, unit: "settings.unit.kg", field: .currentWeightKg)
            }
            numberField("settings.profile.bodyFat", value: $model.form.bodyFatPercent, unit: "settings.unit.percent", field: .bodyFatPercent)
            Picker("onboarding.body.activity", selection: $model.form.activityLevel) {
                if model.form.activityLevel == nil {
                    Text("settings.profile.notSet").tag(ActivityLevel?.none)
                }
                ForEach(ActivityLevel.allCases, id: \.self) { level in
                    Text(level.titleKey).tag(ActivityLevel?.some(level))
                }
            }
            Stepper(value: trainingDaysBinding, in: ProfileEditorModel.trainingDaysRange) {
                LabeledContent("onboarding.body.trainingDays") {
                    Text(model.form.trainingDaysPerWeek ?? 0, format: .number)
                }
            }
            message(.trainingDaysPerWeek)
        } header: {
            Text("settings.profile.section.body")
        } footer: {
            Text("settings.profile.body.footer")
        }
        .listRowBackground(Color.fadioSurface)
    }

    private func numberField(_ title: LocalizedStringKey, value: Binding<Double?>, unit: LocalizedStringKey, field: Field) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            LabeledContent(title) {
                HStack(spacing: 4) {
                    TextField(title, value: value, format: .number.precision(.fractionLength(0...1)))
                        .keyboardType(.decimalPad)
                        .multilineTextAlignment(.trailing)
                        .frame(minWidth: 60, minHeight: 44)
                    Text(unit).foregroundStyle(.secondary)
                }
            }
            message(field)
        }
    }

    @ViewBuilder
    private func message(_ field: Field) -> some View {
        SettingsFieldMessage(issue: model.issues[field]?.settingsMessageKey, serverRefused: model.serverError(for: field) != nil)
    }

    private var birthDateBinding: Binding<Date> {
        let zone = context.timeZone()
        return Binding(
            get: { model.form.birthDate?.settingsDate(in: zone) ?? .now },
            set: { model.form.birthDate = DayKey(date: $0, timeZone: zone) }
        )
    }

    private var birthDateRange: ClosedRange<Date> {
        let calendar = Calendar.current
        return (calendar.date(byAdding: .year, value: -110, to: .now) ?? .distantPast)...(calendar.date(byAdding: .year, value: -13, to: .now) ?? .now)
    }

    private var trainingDaysBinding: Binding<Int> {
        Binding(get: { model.form.trainingDaysPerWeek ?? 0 }, set: { model.form.trainingDaysPerWeek = $0 })
    }
}

/// Choisir un fuseau horaire (c'est lui qui définit « aujourd'hui »).
struct TimeZonePicker: View {
    @Binding var selection: String
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""

    static func name(for identifier: String) -> String {
        guard let zone = TimeZone(identifier: identifier) else { return identifier }
        let city = identifier.split(separator: "/").last.map { $0.replacingOccurrences(of: "_", with: " ") } ?? identifier
        if let name = zone.localizedName(for: .generic, locale: .current) { return "\(city) · \(name)" }
        return city
    }

    private var identifiers: [String] {
        let all = TimeZone.knownTimeZoneIdentifiers
        let trimmed = query.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return all }
        return all.filter { Self.name(for: $0).localizedCaseInsensitiveContains(trimmed) || $0.localizedCaseInsensitiveContains(trimmed) }
    }

    var body: some View {
        List {
            Section {
                Button {
                    selection = TimeZone.current.identifier
                    dismiss()
                } label: {
                    Label("settings.timeZone.useDevice", systemImage: "iphone")
                }
                .frame(minHeight: 44)
            }
            .listRowBackground(Color.fadioSurface)
            Section {
                ForEach(identifiers, id: \.self) { identifier in
                    Button {
                        selection = identifier
                        dismiss()
                    } label: {
                        HStack {
                            Text(verbatim: Self.name(for: identifier)).foregroundStyle(.primary)
                            Spacer()
                            if identifier == selection {
                                Image(systemName: "checkmark").foregroundStyle(Color.fadioVioletText)
                                    .accessibilityHidden(true)
                            }
                        }
                    }
                    .frame(minHeight: 44)
                    .accessibilityAddTraits(identifier == selection ? .isSelected : [])
                }
            }
            .listRowBackground(Color.fadioSurface)
        }
        .searchable(text: $query)
        .settingsFormStyle()
        .navigationTitle(Text("settings.profile.timeZone"))
    }
}
