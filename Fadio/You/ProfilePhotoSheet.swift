import SwiftUI
import PhotosUI
import UIKit
import FadioFeatures

/// Ma photo de profil : la voir en grand, la changer (choisie dans Photos, puis cadrée) ou la retirer.
/// En ligne seulement, comme le reste du profil.
struct ProfilePhotoSheet: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var picked: PhotosPickerItem?
    /// La photo choisie, en cours de cadrage.
    @State private var draft: UIImage?
    @State private var current: UIImage?
    @State private var isSaving = false
    @State private var confirmsRemoval = false
    @State private var errorText: String?

    private var person: PersonRow? { app.youMe }
    private var hasPhoto: Bool { person?.avatarURL != nil }

    var body: some View {
        NavigationStack {
            Group {
                if let draft {
                    PhotoCropper(image: draft, isSaving: isSaving) { image in
                        Task { await save(image) }
                    }
                } else {
                    viewer
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color.fadioBackground.ignoresSafeArea())
            .navigationTitle(draft == nil ? LocalizedStringKey("you.photo.title") : LocalizedStringKey("you.photo.crop.title"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(draft == nil ? LocalizedStringKey("action.done") : LocalizedStringKey("action.cancel")) {
                        if draft == nil { dismiss() } else { draft = nil }
                    }
                    .disabled(isSaving)
                }
            }
            .alert("you.photo.error", isPresented: Binding(get: { errorText != nil }, set: { if !$0 { errorText = nil } })) {
                Button("action.done", role: .cancel) {}
            } message: {
                Text(verbatim: errorText ?? "")
            }
        }
        .interactiveDismissDisabled(isSaving || draft != nil)
        .onChange(of: picked) { _, item in
            guard let item else { return }
            Task { await open(item) }
        }
        .task(id: person?.avatarURL) {
            current = nil
            if let url = person?.avatarURL { current = await AvatarImageLoader.shared.fullImage(for: url) }
        }
    }

    // MARK: Voir

    private var viewer: some View {
        VStack(spacing: FadioSpacing.l) {
            Spacer(minLength: 0)
            Group {
                if let current {
                    Image(uiImage: current)
                        .resizable()
                        .scaledToFill()
                        .accessibilityLabel(Text("you.photo.title"))
                } else {
                    GeometryReader { proxy in
                        // La taille de l'avatar suit le texte : ici, seule la place compte.
                        UserAvatar(person: person, size: min(proxy.size.width, 200), style: .brand)
                            .frame(width: proxy.size.width, height: proxy.size.height)
                    }
                }
            }
            .aspectRatio(1, contentMode: .fit)
            .frame(maxWidth: 320)
            .clipShape(Circle())
            .overlay { if isSaving { ProgressView().controlSize(.large) } }
            Spacer(minLength: 0)
            VStack(spacing: FadioSpacing.s) {
                if !app.isOnline { SettingsOnlineOnlyNote() }
                PhotosPicker(selection: $picked, matching: .images) {
                    Label(hasPhoto ? LocalizedStringKey("you.photo.change") : LocalizedStringKey("you.photo.add"), systemImage: "photo")
                }
                .buttonStyle(.fadioPrimary)
                if hasPhoto {
                    Button(role: .destructive) {
                        confirmsRemoval = true
                    } label: {
                        Text("you.photo.remove")
                            .font(.body.weight(.semibold))
                            .foregroundStyle(Color.fadioCoralText)
                            .frame(maxWidth: .infinity, minHeight: 44)
                    }
                    .buttonStyle(.plain)
                    .confirmationDialog("you.photo.remove.confirm", isPresented: $confirmsRemoval, titleVisibility: .visible) {
                        Button("you.photo.remove", role: .destructive) { Task { await send("") } }
                        Button("action.cancel", role: .cancel) {}
                    }
                }
            }
            .disabled(isSaving || !app.isOnline)
        }
        .padding(FadioSpacing.l)
    }

    // MARK: Changer

    private func open(_ item: PhotosPickerItem) async {
        defer { picked = nil }
        guard let data = try? await item.loadTransferable(type: Data.self), let image = UIImage(data: data) else {
            errorText = String(localized: "you.photo.error.unreadable")
            return
        }
        // Une photo de 48 Mpx n'a pas besoin d'être déplacée en pleine taille sous le doigt.
        draft = await image.byPreparingThumbnail(ofSize: PhotoCrop.previewSize(for: image.size)) ?? image
    }

    private func save(_ image: UIImage) async {
        guard let text = ProfilePhotoEncoder.dataURL(image) else {
            errorText = String(localized: "you.photo.error.unreadable")
            return
        }
        await send(text)
    }

    /// Un texte vide retire la photo.
    private func send(_ avatar: String) async {
        isSaving = true
        defer { isSaving = false }
        do {
            _ = try await app.api.send(Endpoints.updateMe(ProfilePatch(avatarUrl: avatar)))
            await app.reloadProfile()
            draft = nil
            Haptics.success()
        } catch {
            errorText = (error as? APIError)?.userMessage ?? String(localized: "error.generic")
        }
    }
}

/// Du carré cadré à l'image envoyée. La photo voyage avec chaque publication : elle reste légère.
enum ProfilePhotoEncoder {
    static let pixelSide: CGFloat = 480

    static func dataURL(_ image: UIImage) -> String? {
        for quality in [0.82, 0.65, 0.45] {
            if let data = image.jpegData(compressionQuality: quality), let text = AvatarLink.dataURL(jpeg: data) { return text }
        }
        return nil
    }
}

/// Cadrer la photo dans le cercle : un doigt pour la déplacer, deux pour zoomer.
private struct PhotoCropper: View {
    let image: UIImage
    let isSaving: Bool
    let onUse: (UIImage) -> Void

    @State private var crop = PhotoCrop()
    @State private var zoomStart: CGFloat?
    @State private var dragStart: CGSize?
    @State private var side: CGFloat = 0

    var body: some View {
        VStack(spacing: FadioSpacing.l) {
            Spacer(minLength: 0)
            GeometryReader { proxy in
                let side = proxy.size.width
                let size = crop.displaySize(of: image.size, side: side)
                Image(uiImage: image)
                    .resizable()
                    .frame(width: size.width, height: size.height)
                    .offset(crop.offset)
                    .frame(width: side, height: side)
                    .clipShape(Circle())
                    .overlay(Circle().strokeBorder(Color.fadioViolet, lineWidth: 3))
                    .contentShape(Circle())
                    .gesture(drag(side).simultaneously(with: zoom(side)))
                    .onAppear { self.side = side }
                    .onChange(of: side) { _, new in self.side = new }
            }
            .aspectRatio(1, contentMode: .fit)
            .frame(maxWidth: 340)
            .accessibilityElement()
            .accessibilityLabel(Text("you.photo.crop.title"))
            .accessibilityAdjustableAction { direction in
                crop.zoom(to: crop.scale + (direction == .increment ? 0.25 : -0.25), imageSize: image.size, side: side)
            }
            Text("you.photo.crop.hint")
                .font(.subheadline)
                .foregroundStyle(Color.fadioInk2)
                .multilineTextAlignment(.center)
            Spacer(minLength: 0)
            Button {
                onUse(render())
            } label: {
                if isSaving { ProgressView().tint(.white) } else { Text("you.photo.crop.use") }
            }
            .buttonStyle(.fadioPrimary)
            .disabled(isSaving || side <= 0)
        }
        .padding(FadioSpacing.l)
    }

    private func drag(_ side: CGFloat) -> some Gesture {
        DragGesture()
            .onChanged { value in
                let start = dragStart ?? crop.offset
                dragStart = start
                crop.move(to: CGSize(width: start.width + value.translation.width, height: start.height + value.translation.height),
                          imageSize: image.size, side: side)
            }
            .onEnded { _ in dragStart = nil }
    }

    private func zoom(_ side: CGFloat) -> some Gesture {
        MagnifyGesture()
            .onChanged { value in
                let start = zoomStart ?? crop.scale
                zoomStart = start
                crop.zoom(to: start * value.magnification, imageSize: image.size, side: side)
            }
            .onEnded { _ in zoomStart = nil }
    }

    private func render() -> UIImage {
        let target = ProfilePhotoEncoder.pixelSide
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        return UIGraphicsImageRenderer(size: CGSize(width: target, height: target), format: format).image { _ in
            image.draw(in: crop.drawRect(of: image.size, side: side, target: target))
        }
    }
}
