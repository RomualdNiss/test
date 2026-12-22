import SwiftUI
import PhotosUI
import UIKit
import FadioFeatures

/// Le viseur unique : un code-barres se lit tout seul, l'assiette se photographie pour l'analyse IA.
/// Maquette `camHTML` : cadre à coins, capsule de mode (assiette, auto, code-barres), commandes en verre.
struct NutritionCameraView: View {
    let day: DayKey
    let slotKey: String?
    let mode: CameraMode

    @Environment(\.fadioContext) private var context
    @State private var model: MealLogModel?

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            if let model {
                CameraContent(model: model, mode: mode)
            } else {
                ProgressView().tint(.white)
            }
        }
        .task {
            guard model == nil else { return }
            let created = MealLogModel(context: context, day: day, slotKey: slotKey, query: nil,
                                       labels: NutritionText.writeLabels)
            model = created
            await created.load()
        }
    }
}

/// Un code-barres inconnu, à créer (`sheet(item:)`).
private struct UnknownBarcode: Identifiable {
    let code: String
    var id: String { code }
}

/// Ce que montre le bas du viseur.
private enum ScanStatus: Equatable {
    case idle
    case searching
    case offline
    case error(String)
}

private struct CameraContent: View {
    @Bindable var model: MealLogModel
    let mode: CameraMode

    @Environment(AppRouter.self) private var router
    @Environment(AppModel.self) private var app
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var access: CameraAccess = CameraAccess.current
    @State private var handle = ScannerHandle()
    @State private var filter = BarcodeScanFilter()
    @State private var status: ScanStatus = .idle
    @State private var selection: FoodSelection?
    @State private var pendingSelection: FoodSelection?
    @State private var unknown: UnknownBarcode?
    @State private var showsSystemCamera = false
    @State private var pickedPhoto: PhotosPickerItem?
    @State private var isCapturing = false
    @State private var typesBarcode = false
    @State private var typedBarcode = ""
    @State private var toast: String?
    @State private var closesAfterReview = false
    /// Le mode choisi dans la capsule (nil = celui demandé à l'ouverture).
    @State private var chosenMode: CameraMode?
    @State private var scanAtBottom = false

    private var currentMode: CameraMode { chosenMode ?? mode }

    private var slotName: String { NutritionText.slotName(model.slotKey, slots: model.slots) }

    private var sheetIsOpen: Bool {
        selection != nil || unknown != nil || showsSystemCamera || isReviewing
    }

    private var isReviewing: Bool {
        if case .review = model.analysis { return true }
        return false
    }

    private var scannerReady: Bool { access == .granted && ScannerSupport.isUsable }

    var body: some View {
        ZStack {
            cameraLayer
                .ignoresSafeArea()
            if access != .denied {
                legibilityShade
                    .ignoresSafeArea()
                    .allowsHitTesting(false)
                viewfinderFrame
                    .allowsHitTesting(false)
            }
            VStack(spacing: 0) {
                topBar
                Spacer(minLength: FadioSpacing.m)
                bottomPanel
            }
            .environment(\.colorScheme, .dark)
        }
        .task {
            if access == .undetermined { access = await CameraAccess.request() }
        }
        .sheet(item: $selection, onDismiss: { filter.finish(at: .now) }) { selected in
            FoodDetailView(selection: selected, slotName: slotName) { choice in
                let ok = await model.add(selected.food, choice: choice)
                if ok {
                    // Avec la dose : on voit tout de suite ce qui a été compté.
                    var parts = [String(localized: "nutrition.camera.added \(selected.food.name)"), Format.grams(choice.grams)]
                    if let kcal = choice.preview(of: selected.food).kcal { parts.append(NutritionText.kcal(kcal)) }
                    show(parts.joined(separator: " · "))
                }
                return ok
            }
        }
        .sheet(item: $unknown, onDismiss: {
            if let next = pendingSelection {
                pendingSelection = nil
                selection = next
            } else {
                filter.finish(at: .now)
            }
        }) { item in
            FoodEditorView(food: nil, barcode: item.code) { saved in
                pendingSelection = FoodSelection(food: saved)
            }
        }
        .sheet(isPresented: reviewBinding, onDismiss: {
            if closesAfterReview { router.dismissFullScreen() }
        }) {
            if case .review(let editor) = model.analysis {
                MealReviewView(editor: editor, slotName: slotName) { edited in
                    let ok = await model.save(edited)
                    if ok { closesAfterReview = true }
                    return ok
                } onCancel: {
                    model.analysis = .idle
                }
            }
        }
        .fullScreenCover(isPresented: $showsSystemCamera) {
            CameraPicker { image in
                showsSystemCamera = false
                if let image { Task { await analyze(image) } }
            }
            .ignoresSafeArea()
        }
        .onChange(of: pickedPhoto) { _, item in
            guard let item else { return }
            Task {
                pickedPhoto = nil
                if let data = try? await item.loadTransferable(type: Data.self), let image = UIImage(data: data) {
                    await analyze(image)
                }
            }
        }
        .alert("nutrition.camera.typeBarcode", isPresented: $typesBarcode) {
            TextField("nutrition.food.barcode", text: $typedBarcode)
                .keyboardType(.numberPad)
            Button("action.cancel", role: .cancel) { typedBarcode = "" }
            Button("nutrition.camera.search") {
                let code = typedBarcode
                typedBarcode = ""
                filter.reset()
                handleBarcode(code)
            }
        } message: {
            Text("nutrition.camera.typeBarcode.message")
        }
        .sensoryFeedback(.success, trigger: toast) { _, new in new != nil }
    }

    // MARK: Viseur

    @ViewBuilder
    private var cameraLayer: some View {
        switch access {
        case .granted where ScannerSupport.isUsable:
            BarcodeScannerView(handle: handle, isScanning: !sheetIsOpen) { raw in
                handleBarcode(raw)
            }
            .accessibilityLabel(Text("nutrition.camera.viewfinder"))
        case .granted, .undetermined:
            Color(red: 12 / 255, green: 11 / 255, blue: 18 / 255)
        case .denied:
            deniedState
        }
    }

    /// Accès refusé : la mascotte, le message et le chemin vers les réglages.
    private var deniedState: some View {
        ZStack {
            Color(red: 12 / 255, green: 11 / 255, blue: 18 / 255)
            VStack(spacing: FadioSpacing.m) {
                MascotView(pose: .sad, size: 96)
                Text("nutrition.camera.denied.title")
                    .font(.title3.weight(.heavy))
                    .multilineTextAlignment(.center)
                    .accessibilityAddTraits(.isHeader)
                Text("nutrition.camera.denied.message")
                    .font(.subheadline)
                    .foregroundStyle(Color.white.opacity(0.75))
                    .multilineTextAlignment(.center)
                Button {
                    if let url = URL(string: UIApplication.openSettingsURLString) {
                        UIApplication.shared.open(url)
                    }
                } label: {
                    Text("nutrition.camera.denied.action")
                }
                .buttonStyle(.fadioPrimary)
            }
            .foregroundStyle(.white)
            .padding(FadioSpacing.xl)
            .frame(maxWidth: 420)
        }
        .environment(\.colorScheme, .dark)
    }

    /// Un voile en haut et en bas : les commandes restent lisibles sur une image claire.
    private var legibilityShade: some View {
        VStack(spacing: 0) {
            LinearGradient(colors: [Color.black.opacity(0.55), Color.black.opacity(0)], startPoint: .top, endPoint: .bottom)
                .frame(height: 180)
            Spacer(minLength: 0)
            LinearGradient(colors: [Color.black.opacity(0), Color.black.opacity(0.65)], startPoint: .top, endPoint: .bottom)
                .frame(height: 320)
        }
    }

    /// Le cadre à coins : plus large pour un code-barres, carré pour une assiette.
    private var viewfinderFrame: some View {
        let size = frameSize
        return ZStack {
            ViewfinderCorners()
                .stroke(Color.white, style: StrokeStyle(lineWidth: 4, lineCap: .round, lineJoin: .round))
            if showsScanLine {
                Capsule()
                    .fill(Color.fadioViolet)
                    .frame(width: size.width - 36, height: 3)
                    .shadow(color: Color.fadioViolet.opacity(0.8), radius: 6)
                    .offset(y: scanAtBottom ? size.height / 2 - 18 : -size.height / 2 + 18)
                    .onAppear(perform: startScanLine)
                    .onDisappear { scanAtBottom = false }
            }
        }
        .frame(width: size.width, height: size.height)
        .animation(reduceMotion ? nil : FadioMotion.smooth, value: currentMode)
        .offset(y: -40)
        .accessibilityHidden(true)
    }

    private var frameSize: CGSize {
        switch currentMode {
        case .barcode: return CGSize(width: 280, height: 160)
        case .plate: return CGSize(width: 290, height: 290)
        case .auto: return CGSize(width: 280, height: 220)
        }
    }

    private var showsScanLine: Bool {
        scannerReady && currentMode != .plate && !sheetIsOpen && !reduceMotion
    }

    private func startScanLine() {
        guard !reduceMotion else { return }
        withAnimation(.easeInOut(duration: 1.6).repeatForever(autoreverses: true)) {
            scanAtBottom = true
        }
    }

    private var topBar: some View {
        HStack(spacing: FadioSpacing.s) {
            Button {
                router.dismissFullScreen()
            } label: {
                Image(systemName: "xmark")
                    .font(.body.weight(.bold))
                    .frame(width: 44, height: 44)
                    .cameraGlass(in: Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text("nutrition.camera.close"))
            Spacer(minLength: 0)
            Text(verbatim: slotName)
                .font(.headline)
                .lineLimit(1)
                .padding(.horizontal, FadioSpacing.m)
                .frame(minHeight: 44)
                .cameraGlass(in: Capsule())
                .accessibilityAddTraits(.isHeader)
            Spacer(minLength: 0)
            Button {
                typesBarcode = true
            } label: {
                Image(systemName: "keyboard")
                    .font(.body.weight(.semibold))
                    .frame(width: 44, height: 44)
                    .cameraGlass(in: Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text("nutrition.camera.typeBarcode"))
            .accessibilityIdentifier("camera.typeBarcode")
        }
        .foregroundStyle(.white)
        .padding(.horizontal, FadioSpacing.m)
        .padding(.top, FadioSpacing.xs)
    }

    private var bottomPanel: some View {
        VStack(spacing: FadioSpacing.m) {
            if let toast {
                NutritionToast(message: toast)
                    .transition(reduceMotion ? AnyTransition.identity : AnyTransition.move(edge: .bottom).combined(with: .opacity))
            }
            statusView
                .font(.subheadline.weight(.semibold))
                .padding(FadioSpacing.s + 2)
                .frame(maxWidth: .infinity, alignment: .leading)
                .cameraGlass(in: RoundedRectangle(cornerRadius: FadioRadius.card, style: .continuous))
            modePicker
            controls
            recentChips
        }
        .foregroundStyle(.white)
        .padding(.horizontal, FadioSpacing.m)
        .padding(.bottom, FadioSpacing.xs)
    }

    @ViewBuilder
    private var statusView: some View {
        if model.analysis != .idle && !isReviewing {
            AnalysisStatusView(state: model.analysis) {
                model.analysis = .idle
            } openKeySettings: {
                router.present(.settings(.openAIKey))
            } enterManually: {
                router.present(.nutrition(.logMeal(day: model.day, slotKey: model.slotKey, query: nil)))
            }
        } else {
            switch status {
            case .idle:
                Label {
                    Text(hint)
                } icon: {
                    Image(systemName: hintSymbol)
                        .foregroundStyle(Color.white.opacity(0.85))
                }
            case .searching:
                HStack(spacing: FadioSpacing.s) {
                    ProgressView()
                    Text("nutrition.camera.searching")
                }
                .accessibilityElement(children: .combine)
            case .offline:
                Label("nutrition.camera.offline", systemImage: "wifi.slash")
            case .error(let message):
                Label {
                    Text(verbatim: message)
                } icon: {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(.fadioCoral)
                }
            }
        }
    }

    private var hint: LocalizedStringKey {
        switch currentMode {
        case .barcode: return scannerReady ? "nutrition.camera.hint.barcode" : "nutrition.camera.hint.noScanner"
        case .plate: return "nutrition.camera.hint.plate"
        case .auto: return scannerReady ? "nutrition.camera.hint.auto" : "nutrition.camera.hint.noScanner"
        }
    }

    private var hintSymbol: String {
        switch currentMode {
        case .barcode: return "barcode.viewfinder"
        case .plate: return "fork.knife"
        case .auto: return "sparkles"
        }
    }

    /// La capsule de mode : assiette, auto, code-barres. Le code-barres se lit dans tous les modes.
    private var modePicker: some View {
        HStack(spacing: 4) {
            ForEach(Self.modes, id: \.self) { candidate in
                let selected = candidate == currentMode
                Button {
                    chosenMode = candidate
                    Haptics.selection()
                } label: {
                    Text(modeTitle(candidate))
                        .font(.subheadline.weight(.bold))
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                        .foregroundStyle(selected ? Color.black : Color.white)
                        .padding(.horizontal, FadioSpacing.s)
                        .frame(minWidth: 72, minHeight: 44)
                        .background(selected ? Color.white : Color.clear, in: Capsule())
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
        .padding(4)
        .cameraGlass(in: Capsule())
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Text("nutrition.camera.mode.a11y"))
    }

    private static let modes: [CameraMode] = [.plate, .auto, .barcode]

    private func modeTitle(_ candidate: CameraMode) -> LocalizedStringKey {
        switch candidate {
        case .plate: return "nutrition.camera.mode.plate"
        case .auto: return "nutrition.camera.mode.auto"
        case .barcode: return "nutrition.camera.mode.barcode"
        }
    }

    private var controls: some View {
        HStack(alignment: .center) {
            PhotosPicker(selection: $pickedPhoto, matching: .images) {
                Image(systemName: "photo.on.rectangle")
                    .font(.title3.weight(.semibold))
                    .frame(width: 56, height: 56)
                    .cameraGlass(in: Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text("nutrition.camera.library"))
            .disabled(!app.isOnline)
            .opacity(app.isOnline ? 1 : 0.45)

            Spacer()

            Button {
                Task { await capture() }
            } label: {
                ZStack {
                    Circle()
                        .stroke(Color.white, lineWidth: 4)
                        .frame(width: 84, height: 84)
                    Circle()
                        .fill(Color.white)
                        .frame(width: 70, height: 70)
                    if isCapturing || model.analysis == .analyzing {
                        ProgressView().tint(Color.fadioViolet)
                    } else {
                        Image(systemName: "fork.knife")
                            .font(.title2.weight(.bold))
                            .foregroundStyle(.fadioViolet)
                    }
                }
                .opacity(canShoot ? 1 : 0.5)
                .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text("nutrition.camera.shoot"))
            .accessibilityHint(Text("nutrition.camera.shoot.hint"))
            .disabled(!canShoot)

            Spacer()

            Button {
                router.present(.nutrition(.logMeal(day: model.day, slotKey: model.slotKey, query: nil)))
            } label: {
                Image(systemName: "magnifyingglass")
                    .font(.title3.weight(.semibold))
                    .frame(width: 56, height: 56)
                    .cameraGlass(in: Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text("nutrition.camera.search.manual"))
        }
        .padding(.horizontal, FadioSpacing.xs)
    }

    /// Les aliments récents de ce moment, en un geste (la fiche s'ouvre pour choisir la dose).
    @ViewBuilder
    private var recentChips: some View {
        let items = Array((model.recent.value ?? []).prefix(6))
        if !items.isEmpty && !typeSize.isAccessibilitySize {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: FadioSpacing.xs) {
                    ForEach(items, id: \.food.stableKey) { item in
                        Button {
                            selection = FoodSelection(food: item.food, lastGrams: item.lastGrams)
                        } label: {
                            Label {
                                Text(verbatim: item.food.name)
                                    .lineLimit(1)
                            } icon: {
                                Image(systemName: "plus")
                                    .font(.caption.weight(.bold))
                            }
                            .font(.subheadline.weight(.semibold))
                            .padding(.horizontal, FadioSpacing.s)
                            .frame(minHeight: 44)
                            .background(Color.white.opacity(0.16), in: Capsule())
                            .contentShape(Capsule())
                        }
                        .buttonStyle(.plain)
                        .accessibilityHint(Text("nutrition.camera.recent.hint"))
                    }
                }
                .padding(.horizontal, 2)
            }
            .accessibilityElement(children: .contain)
            .accessibilityLabel(Text("nutrition.camera.recent"))
        }
    }

    private var canShoot: Bool {
        app.isOnline && !isCapturing && model.analysis != .analyzing && access == .granted
            && (ScannerSupport.isUsable || CameraPicker.isAvailable)
    }

    // MARK: Actions

    private func handleBarcode(_ raw: String) {
        guard let code = filter.accept(raw, at: .now) else { return }
        status = .searching
        Task {
            let outcome = await model.lookup(barcode: code)
            switch outcome {
            case .found(let food):
                status = .idle
                selection = FoodSelection(food: food, lastGrams: model.lastGrams(for: food))
            case .notFound(let code):
                status = .idle
                unknown = UnknownBarcode(code: code)
            case .offline:
                status = .offline
                filter.finish(at: .now)
            case .failed(let error):
                status = .error(error.userMessage)
                filter.finish(at: .now)
            }
        }
    }

    private func capture() async {
        if ScannerSupport.isUsable {
            isCapturing = true
            let image = try? await handle.capturePhoto()
            isCapturing = false
            if let image { await analyze(image) }
        } else if CameraPicker.isAvailable {
            showsSystemCamera = true
        }
    }

    private func analyze(_ image: UIImage) async {
        model.analysis = .analyzing
        // Réduire et compresser une photo de 12 Mpx prend du temps : hors du fil principal.
        let jpeg = await Task.detached(priority: .userInitiated) { PhotoEncoder.jpeg(from: image) }.value
        guard let jpeg else {
            model.analysis = .idle
            return
        }
        await model.analyze(photo: jpeg)
    }

    private func show(_ message: String) {
        withAnimation(reduceMotion ? nil : .default) { toast = message }
        Task {
            try? await Task.sleep(for: .seconds(2))
            withAnimation(reduceMotion ? nil : .default) {
                if toast == message { toast = nil }
            }
        }
    }

    private var reviewBinding: Binding<Bool> {
        Binding(
            get: { isReviewing },
            set: { presented in if !presented, isReviewing { model.analysis = .idle } }
        )
    }
}

/// Les quatre coins du cadre de visée.
private struct ViewfinderCorners: Shape {
    var length: CGFloat = 30

    func path(in rect: CGRect) -> Path {
        let side = min(length, rect.width / 2, rect.height / 2)
        var path = Path()
        // Haut gauche
        path.move(to: CGPoint(x: rect.minX, y: rect.minY + side))
        path.addLine(to: CGPoint(x: rect.minX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.minX + side, y: rect.minY))
        // Haut droit
        path.move(to: CGPoint(x: rect.maxX - side, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.minY + side))
        // Bas droit
        path.move(to: CGPoint(x: rect.maxX, y: rect.maxY - side))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.maxX - side, y: rect.maxY))
        // Bas gauche
        path.move(to: CGPoint(x: rect.minX + side, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.minX, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.minX, y: rect.maxY - side))
        return path
    }
}

private extension View {
    /// Les commandes du viseur : verre Liquid Glass d'iOS 26.
    func cameraGlass<S: Shape>(in shape: S) -> some View {
        glassEffect(.regular, in: shape)
    }
}
