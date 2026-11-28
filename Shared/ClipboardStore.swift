import CryptoKit
import Foundation
import ImageIO
import UIKit
import UniformTypeIdentifiers

struct ClipItem: Codable, Identifiable, Hashable {
    var id = UUID()
    /// Copied text ("" for images).
    var text: String
    var date = Date()
    var pinned = false
    /// File name of a copied image in the App Group's Clipboard folder (nil for text).
    var imageFile: String?
    /// Content hash, used to avoid storing the same image twice.
    var hash: String?

    var isImage: Bool { imageFile != nil }
}

/// Clipboard history, Gboard-style: unpinned clips expire after an hour, pinned ones stay.
/// Text and images are stored only on this iPhone, in the App Group shared by the app and the keyboard.
///
/// Privacy: the keyboard reads the system clipboard only when you tap the clipboard button or the
/// Paste chip, never in the background (iOS may show its "Allow Paste" prompt when it does).
@MainActor
final class ClipboardStore {
    static let shared = ClipboardStore()

    static let lifetime: TimeInterval = 60 * 60
    private static let maxItems = 30
    private static let maxLength = 5_000
    /// Stored images are downscaled to this many pixels on the long side.
    private static let maxImagePixels = 1600

    private(set) var items: [ClipItem] = []
    private let thumbnails = NSCache<NSString, UIImage>()

    private var folder: URL? {
        guard let base = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: BloopSettings.appGroup)
        else { return nil }
        let dir = base.appendingPathComponent("Clipboard", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    /// Reloads from disk (the app or another keyboard instance may have changed it) and drops expired clips.
    func reload() {
        let data = BloopSettings.defaults.data(forKey: BloopSettings.Key.clipboard) ?? Data()
        items = (try? JSONDecoder().decode([ClipItem].self, from: data)) ?? []
        prune()
    }

    func add(_ text: String) {
        guard BloopSettings.clipboardHistory else { return }
        let clipped = String(text.prefix(Self.maxLength))
        guard !clipped.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        reload()
        let wasPinned = items.first { $0.text == clipped && !$0.isImage }?.pinned ?? false
        items.removeAll { $0.text == clipped && !$0.isImage }
        items.insert(ClipItem(text: clipped, pinned: wasPinned), at: 0)
        save()
    }

    /// Saves a copied image (raw PNG/JPEG/HEIC data), downscaled, de-duplicated by content.
    func addImage(data: Data) {
        guard BloopSettings.clipboardHistory, let folder,
              let jpeg = Self.downscaledJPEG(data, maxPixels: Self.maxImagePixels) else { return }
        let hash = SHA256.hash(data: jpeg).prefix(12).map { String(format: "%02x", $0) }.joined()
        reload()
        if let i = items.firstIndex(where: { $0.hash == hash }) {
            var existing = items.remove(at: i)
            existing.date = Date()
            items.insert(existing, at: 0)
            save()
            return
        }
        let name = "\(hash).jpg"
        do {
            try jpeg.write(to: folder.appendingPathComponent(name), options: .atomic)
        } catch { return }
        items.insert(ClipItem(text: "", imageFile: name, hash: hash), at: 0)
        save()
    }

    func togglePin(_ id: UUID) {
        guard let i = items.firstIndex(where: { $0.id == id }) else { return }
        items[i].pinned.toggle()
        items[i].date = Date()
        save()
    }

    func remove(_ id: UUID) {
        items.removeAll { $0.id == id }
        save()
    }

    /// Removes everything that isn't pinned.
    func clearUnpinned() {
        items.removeAll { !$0.pinned }
        save()
    }

    func clearAll() {
        items = []
        save()
    }

    // MARK: Images

    func imageData(for item: ClipItem) -> Data? {
        guard let name = item.imageFile, let folder else { return nil }
        return try? Data(contentsOf: folder.appendingPathComponent(name))
    }

    /// A small, memory-cheap preview (keyboards have a tight memory limit).
    func thumbnail(for item: ClipItem, maxPixels: Int = 360) -> UIImage? {
        guard let name = item.imageFile, let folder else { return nil }
        if let cached = thumbnails.object(forKey: name as NSString) { return cached }
        let url = folder.appendingPathComponent(name)
        guard let src = CGImageSourceCreateWithURL(url as CFURL, nil),
              let cg = CGImageSourceCreateThumbnailAtIndex(src, 0, Self.thumbOptions(maxPixels)) else { return nil }
        let image = UIImage(cgImage: cg)
        thumbnails.setObject(image, forKey: name as NSString)
        return image
    }

    nonisolated private static func thumbOptions(_ maxPixels: Int) -> CFDictionary {
        [kCGImageSourceCreateThumbnailFromImageAlways: true,
         kCGImageSourceCreateThumbnailWithTransform: true,
         kCGImageSourceThumbnailMaxPixelSize: maxPixels] as CFDictionary
    }

    /// Decodes only as much as needed (ImageIO thumbnailing), then re-encodes as JPEG.
    nonisolated static func downscaledJPEG(_ data: Data, maxPixels: Int) -> Data? {
        guard let src = CGImageSourceCreateWithData(data as CFData, nil),
              let cg = CGImageSourceCreateThumbnailAtIndex(src, 0, thumbOptions(maxPixels)) else { return nil }
        let out = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(out, UTType.jpeg.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(dest, cg, [kCGImageDestinationLossyCompressionQuality: 0.85] as CFDictionary)
        return CGImageDestinationFinalize(dest) ? out as Data : nil
    }

    // MARK: Housekeeping

    private func prune() {
        let cutoff = Date().addingTimeInterval(-Self.lifetime)
        items.removeAll { !$0.pinned && $0.date < cutoff }
        let pinned = items.filter(\.pinned)
        let recent = items.filter { !$0.pinned }.prefix(max(0, Self.maxItems - pinned.count))
        items = items.filter { $0.pinned || recent.contains($0) }
    }

    private func save() {
        prune()
        BloopSettings.defaults.set(try? JSONEncoder().encode(items), forKey: BloopSettings.Key.clipboard)
        deleteOrphanedImages()
    }

    /// Removes image files no clip refers to any more.
    private func deleteOrphanedImages() {
        guard let folder,
              let files = try? FileManager.default.contentsOfDirectory(atPath: folder.path) else { return }
        let keep = Set(items.compactMap(\.imageFile))
        for f in files where !keep.contains(f) {
            try? FileManager.default.removeItem(at: folder.appendingPathComponent(f))
            thumbnails.removeObject(forKey: f as NSString)
        }
    }
}
