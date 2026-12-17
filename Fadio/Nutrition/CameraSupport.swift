import SwiftUI
import UIKit
import AVFoundation
import VisionKit
import Vision
import FadioFeatures

/// L'autorisation d'utiliser l'appareil photo.
enum CameraAccess: Equatable {
    case undetermined, granted, denied

    static var current: CameraAccess {
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized: return .granted
        case .notDetermined: return .undetermined
        default: return .denied
        }
    }

    /// Demande l'accès (la première fois seulement, sinon rend l'état connu).
    static func request() async -> CameraAccess {
        guard current == .undetermined else { return current }
        return await AVCaptureDevice.requestAccess(for: .video) ? .granted : .denied
    }
}

/// Le scanner VisionKit est-il utilisable sur cet appareil (puce récente, accès accordé) ?
enum ScannerSupport {
    @MainActor
    static var isUsable: Bool {
        DataScannerViewController.isSupported && DataScannerViewController.isAvailable
    }
}

/// Garde une référence au scanner pour prendre une photo depuis la vue SwiftUI.
final class ScannerHandle {
    weak var controller: DataScannerViewController?

    @MainActor
    func capturePhoto() async throws -> UIImage? {
        guard let controller else { return nil }
        return try await controller.capturePhoto()
    }
}

/// Le viseur VisionKit : lit les codes-barres alimentaires (EAN-13, EAN-8, UPC-E ; l'UPC-A est lu en EAN-13).
struct BarcodeScannerView: UIViewControllerRepresentable {
    let handle: ScannerHandle
    var isScanning: Bool
    let onBarcode: (String) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(onBarcode: onBarcode)
    }

    func makeUIViewController(context: Context) -> DataScannerViewController {
        let controller = DataScannerViewController(
            recognizedDataTypes: [.barcode(symbologies: [.ean13, .ean8, .upce])],
            qualityLevel: .balanced,
            recognizesMultipleItems: false,
            isHighlightingEnabled: true
        )
        controller.delegate = context.coordinator
        handle.controller = controller
        return controller
    }

    func updateUIViewController(_ controller: DataScannerViewController, context: Context) {
        context.coordinator.onBarcode = onBarcode
        if isScanning, !controller.isScanning {
            try? controller.startScanning()
        } else if !isScanning, controller.isScanning {
            controller.stopScanning()
        }
    }

    static func dismantleUIViewController(_ controller: DataScannerViewController, coordinator: Coordinator) {
        controller.stopScanning()
    }

    @MainActor
    final class Coordinator: NSObject, DataScannerViewControllerDelegate {
        var onBarcode: (String) -> Void

        init(onBarcode: @escaping (String) -> Void) {
            self.onBarcode = onBarcode
        }

        func dataScanner(_ dataScanner: DataScannerViewController, didAdd addedItems: [RecognizedItem],
                         allItems: [RecognizedItem]) {
            for item in addedItems {
                if case .barcode(let barcode) = item, let payload = barcode.payloadStringValue {
                    onBarcode(payload)
                }
            }
        }
    }
}

/// Repli sans VisionKit : l'appareil photo du système, pour photographier l'assiette.
struct CameraPicker: UIViewControllerRepresentable {
    let onImage: (UIImage?) -> Void

    @MainActor
    static var isAvailable: Bool { UIImagePickerController.isSourceTypeAvailable(.camera) }

    func makeCoordinator() -> Coordinator {
        Coordinator(onImage: onImage)
    }

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        picker.sourceType = .camera
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ picker: UIImagePickerController, context: Context) {}

    @MainActor
    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        let onImage: (UIImage?) -> Void

        init(onImage: @escaping (UIImage?) -> Void) {
            self.onImage = onImage
        }

        func imagePickerController(_ picker: UIImagePickerController,
                                   didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            onImage(info[.originalImage] as? UIImage)
        }

        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
            onImage(nil)
        }
    }
}

/// Réduit la photo (côté le plus long 1024 px) et la compresse en JPEG pour l'analyse IA.
enum PhotoEncoder {
    static func jpeg(from image: UIImage) -> Data? {
        let pixelWidth = Double(image.size.width * image.scale)
        let pixelHeight = Double(image.size.height * image.scale)
        let target = MealPhoto.targetSize(width: pixelWidth, height: pixelHeight)
        guard target.width > 0, target.height > 0 else { return nil }
        let size = CGSize(width: target.width, height: target.height)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let resized = UIGraphicsImageRenderer(size: size, format: format).image { _ in
            image.draw(in: CGRect(origin: .zero, size: size))
        }
        // On s'arrête à la première qualité assez légère ; sinon on garde la plus compressée.
        var encodings: [Data] = []
        for quality in MealPhoto.qualities {
            guard let data = resized.jpegData(compressionQuality: CGFloat(quality)) else { continue }
            if data.count <= MealPhoto.maxBytes { return data }
            encodings.append(data)
        }
        return MealPhoto.pick(encodings)
    }
}
