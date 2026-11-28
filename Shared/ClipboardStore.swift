import Foundation

struct ClipItem: Codable, Identifiable, Hashable {
    var id = UUID()
    var text: String
    var date = Date()
    var pinned = false
}

/// Clipboard history, Gboard-style: unpinned clips expire after an hour, pinned ones stay.
/// Stored only on this iPhone, in the App Group shared by the app and the keyboard.
///
/// Privacy: the keyboard reads the system clipboard only when you tap 📋 or the Paste chip,
/// never in the background (iOS may show its "Allow Paste" prompt when it does).
@MainActor
final class ClipboardStore {
    static let shared = ClipboardStore()

    static let lifetime: TimeInterval = 60 * 60
    private static let maxItems = 30
    private static let maxLength = 5_000

    private(set) var items: [ClipItem] = []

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
        let wasPinned = items.first { $0.text == clipped }?.pinned ?? false
        items.removeAll { $0.text == clipped }
        items.insert(ClipItem(text: clipped, pinned: wasPinned), at: 0)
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
    }
}
