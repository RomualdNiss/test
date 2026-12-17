import SwiftUI
import PhotosUI
import UIKit
import FadioFeatures

/// Le viseur unique : un code-barres se lit tout seul, l'assiette se photographie pour l'analyse IA.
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

    private var slotName: String { NutritionText.slotName(model.slotKey, slots: model.slots) }

    private var sheetIsOpen: Bool {
        selection != nil || unknown != nil || showsSystemCamera || isReviewing
    }

    private var isReviewing: Bool {
        if case .review = model.analysis { return true }
        return false
    }

    var body: some View {
        ZStack {
            cameraLayer
                .ignoresSafeArea()
            VStack(spacing: 0) {
                topBar
                Spacer()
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
                if ok { show(String(localized: "nutrition.camera.added \(selected.food.name)")) }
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
            Color.black
        case .denied:
            ContentUnavailableView {
                Label("nutrition.camera.denied.title", systemImage: "camera.fill")
            } description: {
                Text("nutrition.camera.denied.message")
            } actions: {
                Button("nutrition.camera.denied.action") {
                    if let url = URL(string: UIApplication.openSettingsURLString) {
                        UIApplication.shared.open(url)
                    }
                }
                .buttonStyle(.borderedProminent)
            }
            .environment(\.colorScheme, .dark)
        }
    }

    private var topBar: some View {
        HStack {
            Button {
                router.dismissFullScreen()
            } label: {
                Image(systemName: "xmark")
                    .font(.body.weight(.semibold))
                    .frame(width: 44, height: 44)
                    .background(.ultraThinMaterial, in: Circle())
            }
            .accessibilityLabel(Text("nutrition.camera.close"))
            Spacer()
            Text(verbatim: slotName)
                .font(.headline)
                .padding(.horizontal, 14)
                .frame(minHeight: 44)
                .background(.ultraThinMaterial, in: Capsule())
            Spacer()
            Button {
                typesBarcode = true
            } label: {
                Image(systemName: "keyboard")
                    .frame(width: 44, height: 44)
                    .background(.ultraThinMaterial, in: Circle())
            }
            .accessibilityLabel(Text("nutrition.camera.typeBarcode"))
        }
        .foregroundStyle(.white)
        .padding(.horizontal)
        .padding(.top, 8)
    }

    private var bottomPanel: some View {
        VStack(spacing: 16) {
            if let toast {
                Label(toast, systemImage: "checkmark.circle.fill")
                    .font(.footnote.weight(.semibold))
                    .padding(.horizontal, 14)
                    .frame(minHeight: 44)
                    .background(.ultraThinMaterial, in: Capsule())
                    .transition(reduceMotion ? AnyTransition.identity : AnyTransition.move(edge: .bottom).combined(with: .opacity))
            }
            statusView
                .padding(14)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            controls
        }
        .foregroundStyle(.white)
        .padding()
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
                Text(hint)
                    .font(.callout)
            case .searching:
                HStack(spacing: 12) {
                    ProgressView()
                    Text("nutrition.camera.searching")
                }
            case .offline:
                Label("nutrition.camera.offline", systemImage: "wifi.slash")
            case .error(let message):
                Text(verbatim: message)
            }
        }
    }

    private var hint: LocalizedStringKey {
        let scannerReady = access == .granted && ScannerSupport.isUsable
        switch mode {
        case .barcode: return scannerReady ? "nutrition.camera.hint.barcode" : "nutrition.camera.hint.noScanner"
        case .plate: return "nutrition.camera.hint.plate"
        case .auto: return scannerReady ? "nutrition.camera.hint.auto" : "nutrition.camera.hint.noScanner"
        }
    }

    private var controls: some View {
        HStack(alignment: .center) {
            PhotosPicker(selection: $pickedPhoto, matching: .images) {
                Image(systemName: "photo.on.rectangle")
                    .font(.title3)
                    .frame(width: 56, height: 56)
                    .background(.ultraThinMaterial, in: Circle())
            }
            .accessibilityLabel(Text("nutrition.camera.library"))
            .disabled(!app.isOnline)

            Spacer()

            Button {
                Task { await capture() }
            } label: {
                ZStack {
                    Circle().fill(.white).frame(width: 72, height: 72)
                    Circle().stroke(.white, lineWidth: 4).frame(width: 84, height: 84)
                    if isCapturing || model.analysis == .analyzing {
                        ProgressView().tint(.black)
                    } else {
                        Image(systemName: "fork.knife")
                            .font(.title2)
                            .foregroundStyle(.black)
                    }
                }
            }
            .accessibilityLabel(Text("nutrition.camera.shoot"))
            .accessibilityHint(Text("nutrition.camera.shoot.hint"))
            .disabled(!canShoot)

            Spacer()

            Button {
                router.present(.nutrition(.logMeal(day: model.day, slotKey: model.slotKey, query: nil)))
            } label: {
                Image(systemName: "magnifyingglass")
                    .font(.title3)
                    .frame(width: 56, height: 56)
                    .background(.ultraThinMaterial, in: Circle())
            }
            .accessibilityLabel(Text("nutrition.camera.search.manual"))
        }
        .padding(.horizontal, 8)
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
