import SwiftUI
import PhotosUI
import UIKit
import ImageIO
import FadioFeatures

/// Mes photos de progression : avant / après avec un curseur, puis toutes les photos par date.
/// Tout reste sur l'iPhone ; rien ne passe par le serveur.
struct ProgressPhotosView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.fadioContext) private var context
    @State private var library: ProgressPhotoLibrary?
    @State private var pose: ProgressPose = .front
    /// Les deux photos choisies ; nil : la première et la dernière.
    @State private var before: ProgressPhoto?
    @State private var after: ProgressPhoto?
    @State private var showsCamera = false
    @State private var showsPicker = false
    @State private var picked: PhotosPickerItem?
    /// Prise par l'appareil photo : sa fiche s'ouvre une fois l'appareil refermé.
    @State private var shot: UIImage?
    @State private var draft: ProgressPhotoDraft?
    @State private var opened: ProgressPhoto?
    @State private var errorText: String?

    var body: some View {
        Group {
            if let library {
                content(library)
            } else {
                LoadingStateView()
            }
        }
        .background(Color.fadioBackground.ignoresSafeArea())
        .modifier(HiddenInAppSwitcher())
        .navigationTitle("you.progress.title")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                addMenu { Image(systemName: "plus").frame(width: 44, height: 44) }
                    .accessibilityLabel(Text("you.progress.add"))
            }
        }
        .onAppear(perform: open)
        .photosPicker(isPresented: $showsPicker, selection: $picked, matching: .images)
        .onChange(of: picked) { _, item in
            guard let item else { return }
            Task { await read(item) }
        }
        .fullScreenCover(isPresented: $showsCamera, onDismiss: useShot) {
            CameraPicker { image in
                shot = image
                showsCamera = false
            }
            .ignoresSafeArea()
        }
        .sheet(item: $draft) { draft in
            ProgressPhotoForm(image: draft.image, day: draft.day, pose: pose, today: context.today, context: context) { day, chosen in
                save(draft.image, day: day, pose: chosen)
            }
        }
        .sheet(item: $opened) { photo in
            if let library {
                ProgressPhotoDetail(photo: photo, library: library, context: context) { forgetChoice(photo) }
            }
        }
        .alert("you.progress.error", isPresented: Binding(get: { errorText != nil }, set: { if !$0 { errorText = nil } })) {
            Button("action.ok", role: .cancel) {}
        } message: {
            Text(verbatim: errorText ?? "")
        }
    }

    private func open() {
        guard library == nil else { return }
        let root = URL.applicationSupportDirectory.appending(path: "Fadio", directoryHint: .isDirectory)
        let made = ProgressPhotoLibrary(folder: ProgressPhotoLibrary.folder(in: root, userID: app.userID ?? "demo"))
        pose = made.latestPose
        library = made
    }

    @ViewBuilder
    private func content(_ library: ProgressPhotoLibrary) -> some View {
        if library.photos.isEmpty {
            FadioEmptyState(pose: .tip, title: "you.progress.empty.title", message: "you.progress.empty.message") {
                addMenu { Label("you.progress.add", systemImage: "camera.fill") }
                    .menuStyle(.button)
                    .buttonStyle(.fadioPrimary)
            }
        } else {
            ScrollView {
                VStack(alignment: .leading, spacing: FadioSpacing.l) {
                    Picker("you.progress.pose", selection: $pose) {
                        ForEach(ProgressPose.allCases, id: \.self) { item in
                            Text(ProgressPhotoText.pose(item)).tag(item)
                        }
                    }
                    .pickerStyle(.segmented)
                    .onChange(of: pose) {
                        Haptics.selection()
                        before = nil
                        after = nil
                    }
                    comparison(library)
                    grid(library)
                    Label("you.progress.private", systemImage: "lock.fill")
                        .font(.footnote)
                        .foregroundStyle(Color.fadioInk2)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.horizontal, FadioSpacing.m)
                .padding(.bottom, FadioSpacing.xxl)
            }
        }
    }

    // MARK: Avant / après

    @ViewBuilder
    private func comparison(_ library: ProgressPhotoLibrary) -> some View {
        if let ends = library.firstAndLast(pose: pose) {
            let left = before ?? ends.before
            let right = after ?? ends.after
            FadioCard {
                BeforeAfterSlider(before: library.url(for: left), after: library.url(for: right))
                    .id("\(left.id)-\(right.id)")
                HStack(alignment: .top) {
                    dateMenu("you.progress.before", selected: left, in: library) { before = $0 }
                    Spacer(minLength: FadioSpacing.s)
                    dateMenu("you.progress.after", selected: right, in: library) { after = $0 }
                }
                Text("you.progress.gap \(abs(DayMath.days(from: left.day, to: right.day)))")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Color.fadioInk2)
                    .frame(maxWidth: .infinity)
            }
        } else {
            FadioCard {
                FadioEmptyLine("you.progress.needTwo", pose: .chrono)
            }
        }
    }

    private func dateMenu(_ title: LocalizedStringKey, selected: ProgressPhoto, in library: ProgressPhotoLibrary,
                          choose: @escaping (ProgressPhoto) -> Void) -> some View {
        Menu {
            ForEach(library.photos(pose: pose)) { photo in
                Button {
                    choose(photo)
                } label: {
                    if photo.id == selected.id {
                        Label(ProgressPhotoText.day(photo.day, context: context), systemImage: "checkmark")
                    } else {
                        Text(verbatim: ProgressPhotoText.day(photo.day, context: context))
                    }
                }
            }
        } label: {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Color.fadioInk2)
                HStack(spacing: FadioSpacing.xxs) {
                    Text(verbatim: ProgressPhotoText.day(selected.day, context: context))
                        .font(.subheadline.weight(.heavy))
                    Image(systemName: "chevron.up.chevron.down")
                        .font(.caption2.weight(.bold))
                        .accessibilityHidden(true)
                }
                .foregroundStyle(Color.fadioVioletText)
            }
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
    }

    // MARK: Toutes les photos

    @ViewBuilder
    private func grid(_ library: ProgressPhotoLibrary) -> some View {
        let list = library.photos(pose: pose)
        if !list.isEmpty {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 100), spacing: FadioSpacing.s)], spacing: FadioSpacing.s) {
                ForEach(list) { photo in
                    Button {
                        opened = photo
                    } label: {
                        VStack(alignment: .leading, spacing: FadioSpacing.xxs) {
                            ProgressPhotoFrame(url: library.url(for: photo), maxPixel: 480)
                                .clipShape(RoundedRectangle(cornerRadius: FadioRadius.control, style: .continuous))
                            Text(verbatim: ProgressPhotoText.day(photo.day, context: context))
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(Color.fadioInk2)
                                .lineLimit(1)
                                .minimumScaleFactor(0.8)
                        }
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(Text(verbatim: ProgressPhotoText.day(photo.day, context: context)))
                    .accessibilityAddTraits(.isImage)
                }
            }
        }
    }

    // MARK: Ajouter

    private func addMenu<Content: View>(@ViewBuilder label: () -> Content) -> some View {
        Menu {
            if CameraPicker.isAvailable {
                Button {
                    Task { await openCamera() }
                } label: {
                    Label("you.progress.take", systemImage: "camera")
                }
            }
            Button {
                showsPicker = true
            } label: {
                Label("you.progress.choose", systemImage: "photo.on.rectangle")
            }
        } label: {
            label()
        }
    }

    private func openCamera() async {
        let access = await CameraAccess.request()
        if access == .granted {
            showsCamera = true
        } else {
            errorText = String(localized: "you.progress.error.camera")
        }
    }

    private func useShot() {
        guard let image = shot else { return }
        shot = nil
        draft = ProgressPhotoDraft(image: image, day: context.today)
    }

    private func read(_ item: PhotosPickerItem) async {
        defer { picked = nil }
        guard let data = try? await item.loadTransferable(type: Data.self), let image = UIImage(data: data) else {
            errorText = String(localized: "you.photo.error.unreadable")
            return
        }
        let taken = ProgressPhotoDate.day(exif: ProgressPhotoImage.takenAt(data), today: context.today)
        draft = ProgressPhotoDraft(image: image, day: taken ?? context.today)
    }

    private func save(_ image: UIImage, day: DayKey, pose chosen: ProgressPose) {
        guard let library else { return }
        Task {
            let jpeg = await Task.detached(priority: .userInitiated) { ProgressPhotoImage.jpeg(image) }.value
            do {
                guard let jpeg else { throw CocoaError(.fileWriteUnknown) }
                try library.add(jpeg: jpeg, day: day, pose: chosen)
                pose = chosen
                // La nouvelle photo se voit tout de suite dans la comparaison.
                before = nil
                after = nil
                Haptics.success()
            } catch {
                errorText = String(localized: "you.progress.error.save")
            }
        }
    }

    /// La photo a changé ou disparu : la comparaison revient à la première et la dernière.
    private func forgetChoice(_ photo: ProgressPhoto) {
        if before?.id == photo.id { before = nil }
        if after?.id == photo.id { after = nil }
    }
}

/// Le sélecteur d'apps d'iOS garde une image de l'écran : elle ne doit pas montrer ces photos.
private struct HiddenInAppSwitcher: ViewModifier {
    @Environment(\.scenePhase) private var scenePhase

    func body(content: Content) -> some View {
        content.overlay {
            if scenePhase != .active {
                Color.fadioBackground.ignoresSafeArea()
                    .overlay { Image(systemName: "lock.fill").font(.largeTitle).foregroundStyle(Color.fadioInk3) }
                    .accessibilityHidden(true)
            }
        }
    }
}

/// Une photo choisie, pas encore rangée.
private struct ProgressPhotoDraft: Identifiable {
    let id = UUID()
    let image: UIImage
    let day: DayKey
}

// MARK: Curseur

/// Deux photos superposées ; le trait se déplace pour découvrir l'une ou l'autre.
private struct BeforeAfterSlider: View {
    let before: URL
    let after: URL
    @State private var position: CGFloat = 0.5
    private static let space = "beforeAfter"

    var body: some View {
        // Le cadre donne la taille ; les photos se posent dessus.
        Color.fadioSurface2
            .aspectRatio(3.0 / 4.0, contentMode: .fit)
            .overlay {
                GeometryReader { proxy in
                    let width = proxy.size.width
                    let x = width * position
                    ZStack(alignment: .topLeading) {
                        ProgressPhotoFrame(url: after, maxPixel: 1600)
                        ProgressPhotoFrame(url: before, maxPixel: 1600)
                            .mask(alignment: .leading) { Rectangle().frame(width: x) }
                        tag("you.progress.before")
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .opacity(position > 0.25 ? 1 : 0)
                        tag("you.progress.after")
                            .frame(maxWidth: .infinity, alignment: .trailing)
                            .opacity(position < 0.75 ? 1 : 0)
                        handle(height: proxy.size.height)
                            .position(x: x, y: proxy.size.height / 2)
                            // Seulement sur le trait : ailleurs, le doigt fait défiler l'écran.
                            .gesture(
                                DragGesture(minimumDistance: 0, coordinateSpace: .named(Self.space))
                                    .onChanged { value in
                                        guard width > 0 else { return }
                                        position = min(max(value.location.x / width, 0), 1)
                                    }
                            )
                    }
                    .coordinateSpace(.named(Self.space))
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: FadioRadius.control, style: .continuous))
            .accessibilityElement()
            .accessibilityLabel(Text("you.progress.slider"))
            .accessibilityValue(Text(verbatim: Double(position).formatted(.percent.precision(.fractionLength(0)))))
            .accessibilityAdjustableAction { direction in
                position = min(max(position + (direction == .increment ? 0.1 : -0.1), 0), 1)
            }
    }

    private func handle(height: CGFloat) -> some View {
        ZStack {
            Rectangle()
                .fill(Color.white)
                .frame(width: 3, height: height)
            Circle()
                .fill(Color.fadioViolet)
                .frame(width: 44, height: 44)
                .overlay(Circle().strokeBorder(Color.white, lineWidth: 3))
                .overlay {
                    Image(systemName: "arrow.left.and.right")
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(Color.white)
                }
        }
        .frame(width: 56, height: height)
        .contentShape(Rectangle())
    }

    private func tag(_ text: LocalizedStringKey) -> some View {
        Text(text)
            .font(.caption.weight(.bold))
            .foregroundStyle(Color.white)
            .padding(.horizontal, FadioSpacing.xs)
            .padding(.vertical, FadioSpacing.xxs)
            .background(Color.black.opacity(0.55), in: Capsule())
            .padding(FadioSpacing.xs)
    }
}

/// Une photo dans un cadre 3:4, réduite à la taille utile.
private struct ProgressPhotoFrame: View {
    let url: URL
    let maxPixel: Int
    @State private var image: UIImage?

    var body: some View {
        Color.fadioSurface2
            .aspectRatio(3.0 / 4.0, contentMode: .fit)
            .overlay {
                if let image {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFill()
                }
            }
            .clipped()
            .task(id: url) {
                let url = self.url, maxPixel = self.maxPixel
                image = await Task.detached(priority: .userInitiated) { ProgressPhotoImage.load(url, maxPixel: maxPixel) }.value
            }
    }
}

// MARK: Fiche

/// Avant de ranger une photo : son jour et sa pose.
private struct ProgressPhotoForm: View {
    let image: UIImage
    let today: DayKey
    let context: FadioContext
    let onSave: (DayKey, ProgressPose) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var date: Date
    @State private var pose: ProgressPose

    init(image: UIImage, day: DayKey, pose: ProgressPose, today: DayKey, context: FadioContext, onSave: @escaping (DayKey, ProgressPose) -> Void) {
        self.image = image
        self.today = today
        self.context = context
        self.onSave = onSave
        _date = State(initialValue: context.startOfDay(day))
        _pose = State(initialValue: pose)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFit()
                        .frame(maxWidth: .infinity, maxHeight: 360)
                        .clipShape(RoundedRectangle(cornerRadius: FadioRadius.control, style: .continuous))
                        .accessibilityLabel(Text("you.progress.title"))
                }
                .listRowBackground(Color.fadioSurface)
                Section {
                    ProgressPhotoFields(date: $date, pose: $pose, today: today, context: context)
                } footer: {
                    Text("you.progress.tip")
                }
                .listRowBackground(Color.fadioSurface)
            }
            .settingsFormStyle()
            .navigationTitle("you.progress.new")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("action.cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("you.progress.save") {
                        onSave(context.day(for: date), pose)
                        dismiss()
                    }
                    .accessibilityIdentifier("you.progress.save")
                }
            }
        }
        .modifier(HiddenInAppSwitcher())
    }
}

private struct ProgressPhotoFields: View {
    @Binding var date: Date
    @Binding var pose: ProgressPose
    let today: DayKey
    let context: FadioContext

    var body: some View {
        // Le jour se lit dans le fuseau du profil, comme partout dans l'app.
        DatePicker("you.progress.date", selection: $date, in: ...context.startOfDay(today), displayedComponents: .date)
            .environment(\.timeZone, context.timeZone())
        Picker("you.progress.pose", selection: $pose) {
            ForEach(ProgressPose.allCases, id: \.self) { item in
                Text(ProgressPhotoText.pose(item)).tag(item)
            }
        }
    }
}

/// Une photo en grand : corriger son jour ou sa pose, la partager, la supprimer.
private struct ProgressPhotoDetail: View {
    let library: ProgressPhotoLibrary
    let context: FadioContext
    let onChange: () -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var photo: ProgressPhoto
    @State private var date: Date
    @State private var pose: ProgressPose
    @State private var image: UIImage?
    @State private var confirmsRemoval = false
    @State private var failed = false

    init(photo: ProgressPhoto, library: ProgressPhotoLibrary, context: FadioContext, onChange: @escaping () -> Void) {
        self.library = library
        self.context = context
        self.onChange = onChange
        _photo = State(initialValue: photo)
        _date = State(initialValue: context.startOfDay(photo.day))
        _pose = State(initialValue: photo.pose)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Group {
                        if let image {
                            Image(uiImage: image).resizable().scaledToFit()
                        } else {
                            ProgressView().frame(maxWidth: .infinity, minHeight: 240)
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .clipShape(RoundedRectangle(cornerRadius: FadioRadius.control, style: .continuous))
                    .accessibilityLabel(Text(verbatim: ProgressPhotoText.day(photo.day, context: context)))
                }
                .listRowBackground(Color.fadioSurface)
                Section {
                    ProgressPhotoFields(date: $date, pose: $pose, today: context.today, context: context)
                }
                .listRowBackground(Color.fadioSurface)
                Section {
                    ShareLink(item: library.url(for: photo)) {
                        Label("you.progress.share", systemImage: "square.and.arrow.up")
                    }
                    .frame(minHeight: 44)
                    Button(role: .destructive) {
                        confirmsRemoval = true
                    } label: {
                        Label("you.progress.delete", systemImage: "trash")
                            .foregroundStyle(Color.fadioCoralText)
                    }
                    .frame(minHeight: 44)
                    .confirmationDialog("you.progress.delete.confirm", isPresented: $confirmsRemoval, titleVisibility: .visible) {
                        Button("you.progress.delete", role: .destructive) { remove() }
                        Button("action.cancel", role: .cancel) {}
                    }
                }
                .listRowBackground(Color.fadioSurface)
            }
            .settingsFormStyle()
            .navigationTitle(Text(verbatim: ProgressPhotoText.day(photo.day, context: context)))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("action.done") { finish() }
                }
            }
            .alert("you.progress.error", isPresented: $failed) {
                Button("action.ok", role: .cancel) {}
            } message: {
                Text("you.progress.error.save")
            }
        }
        .modifier(HiddenInAppSwitcher())
        // Fermer en balayant garde aussi les corrections : le bouton OK n'est qu'un raccourci.
        .onDisappear { _ = apply() }
        .task {
            let url = library.url(for: photo)
            image = await Task.detached(priority: .userInitiated) { ProgressPhotoImage.load(url, maxPixel: 2048) }.value
        }
    }

    private func finish() {
        if apply() { dismiss() } else { failed = true }
    }

    private func apply() -> Bool {
        guard library.photos.contains(photo) else { return true }
        guard let changed = try? library.update(photo, day: context.day(for: date), pose: pose) else { return false }
        if changed != photo {
            photo = changed
            onChange()
        }
        return true
    }

    private func remove() {
        do {
            try library.remove(photo)
            onChange()
            dismiss()
        } catch {
            failed = true
        }
    }
}

// MARK: Textes et images

private enum ProgressPhotoText {
    static func pose(_ pose: ProgressPose) -> LocalizedStringKey {
        switch pose {
        case .front: return "you.progress.pose.front"
        case .side: return "you.progress.pose.side"
        case .back: return "you.progress.pose.back"
        }
    }

    static func day(_ day: DayKey, context: FadioContext) -> String {
        var style = Date.FormatStyle.dateTime.day().month(.abbreviated).year()
        style.timeZone = context.timeZone()
        return context.startOfDay(day).formatted(style)
    }
}

private enum ProgressPhotoImage {
    /// Assez pour un plein écran, sans garder 10 Mo par photo.
    static let longestSide: CGFloat = 2048

    /// Redessinée : ni lieu ni appareil dans le fichier gardé (et donc rien de tel dans une photo partagée).
    static func jpeg(_ image: UIImage) -> Data? {
        let pixels = CGSize(width: image.size.width * image.scale, height: image.size.height * image.scale)
        guard pixels.width > 0, pixels.height > 0 else { return nil }
        let ratio = min(1, longestSide / max(pixels.width, pixels.height))
        let size = CGSize(width: (pixels.width * ratio).rounded(), height: (pixels.height * ratio).rounded())
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        return UIGraphicsImageRenderer(size: size, format: format).image { _ in
            image.draw(in: CGRect(origin: .zero, size: size))
        }.jpegData(compressionQuality: 0.85)
    }

    static func load(_ url: URL, maxPixel: Int) -> UIImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        let options = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixel,
        ] as [CFString: Any] as CFDictionary
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options).map { UIImage(cgImage: $0) }
    }

    /// La date de prise de vue inscrite dans la photo.
    static func takenAt(_ data: Data) -> String? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let exif = properties[kCGImagePropertyExifDictionary] as? [CFString: Any] else { return nil }
        return exif[kCGImagePropertyExifDateTimeOriginal] as? String
    }
}
