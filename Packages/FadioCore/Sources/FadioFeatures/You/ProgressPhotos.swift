import Foundation
import Observation

// Les photos de progression : gardées sur cet iPhone, jamais envoyées. Le nom de chaque fichier dit tout
// (jour, pose, identifiant) : pas d'index à part qui pourrait se perdre ou contredire le dossier.

public enum ProgressPose: String, CaseIterable, Equatable, Hashable, Sendable {
    case front, side, back
}

public struct ProgressPhoto: Equatable, Hashable, Identifiable, Sendable {
    public var id: String
    public var day: DayKey
    public var pose: ProgressPose

    var fileName: String { "\(day.rawValue)_\(pose.rawValue)_\(id).jpg" }

    init(id: String, day: DayKey, pose: ProgressPose) {
        self.id = id
        self.day = day
        self.pose = pose
    }

    init?(fileName: String) {
        guard fileName.hasSuffix(".jpg") else { return nil }
        let parts = fileName.dropLast(4).split(separator: "_").map(String.init)
        guard parts.count == 3, let day = DayKey(parts[0]), let pose = ProgressPose(rawValue: parts[1]) else { return nil }
        self.init(id: parts[2], day: day, pose: pose)
    }
}

@MainActor
@Observable
public final class ProgressPhotoLibrary {
    /// De la plus récente à la plus ancienne.
    public private(set) var photos: [ProgressPhoto] = []
    private let folder: URL
    private let now: @Sendable () -> Date

    public init(folder: URL, now: @escaping @Sendable () -> Date = { Date() }) {
        self.folder = folder
        self.now = now
        reload()
    }

    /// L'identifiant du compte est dans le nom : chacun voit les siennes, et effacer le compte efface le dossier.
    public static func folder(in root: URL, userID: String) -> URL {
        root.appendingPathComponent("photos-\(userID)", isDirectory: true)
    }

    public func reload() {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
        photos = names.compactMap(ProgressPhoto.init(fileName:)).sorted(by: Self.isNewer)
    }

    public func url(for photo: ProgressPhoto) -> URL { folder.appendingPathComponent(photo.fileName) }

    public func photos(pose: ProgressPose) -> [ProgressPhoto] { photos.filter { $0.pose == pose } }

    /// La première et la dernière photo d'une pose ; nil avec moins de deux photos.
    public func firstAndLast(pose: ProgressPose) -> (before: ProgressPhoto, after: ProgressPhoto)? {
        let list = photos(pose: pose)
        guard list.count >= 2, let before = list.last, let after = list.first else { return nil }
        return (before, after)
    }

    /// La pose à ouvrir : celle de la dernière photo.
    public var latestPose: ProgressPose { photos.first?.pose ?? .front }

    @discardableResult
    public func add(jpeg: Data, day: DayKey, pose: ProgressPose) throws -> ProgressPhoto {
        try prepareFolder()
        // L'heure d'ajout devant : deux photos du même jour restent dans l'ordre.
        let id = String(format: "%011lld", Int64(now().timeIntervalSince1970)) + "-" + String(UUID().uuidString.prefix(8))
        let photo = ProgressPhoto(id: id, day: day, pose: pose)
        #if os(iOS)
        // Illisible tant que l'iPhone est verrouillé.
        try jpeg.write(to: url(for: photo), options: [.atomic, .completeFileProtection])
        #else
        try jpeg.write(to: url(for: photo), options: .atomic)
        #endif
        insert(photo)
        return photo
    }

    /// Corrige le jour ou la pose.
    @discardableResult
    public func update(_ photo: ProgressPhoto, day: DayKey, pose: ProgressPose) throws -> ProgressPhoto {
        let changed = ProgressPhoto(id: photo.id, day: day, pose: pose)
        guard changed != photo else { return photo }
        try FileManager.default.moveItem(at: url(for: photo), to: url(for: changed))
        photos.removeAll { $0.id == photo.id }
        insert(changed)
        return changed
    }

    public func remove(_ photo: ProgressPhoto) throws {
        try FileManager.default.removeItem(at: url(for: photo))
        photos.removeAll { $0.id == photo.id }
    }

    private func insert(_ photo: ProgressPhoto) {
        photos.append(photo)
        photos.sort(by: Self.isNewer)
    }

    private static func isNewer(_ lhs: ProgressPhoto, _ rhs: ProgressPhoto) -> Bool {
        lhs.day == rhs.day ? lhs.id > rhs.id : lhs.day > rhs.day
    }

    private func prepareFolder() throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        #if os(iOS)
        // « Seulement sur cet iPhone » : pas non plus dans la sauvegarde iCloud.
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        var target = folder
        try target.setResourceValues(values)
        #endif
    }
}

public enum ProgressPhotoDate {
    /// Le jour où une photo a été prise, lu dans ses informations (`2026:12:25 08:30:00`) ; nil si illisible ou à venir.
    public static func day(exif: String?, today: DayKey) -> DayKey? {
        guard let exif, let day = DayKey(exif.prefix(10).replacingOccurrences(of: ":", with: "-")), day <= today else { return nil }
        return day
    }
}
