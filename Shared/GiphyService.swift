import Foundation

struct GIFItem: Identifiable, Hashable, Codable, Sendable {
    let id: String
    let title: String
    /// Small animated preview for the grid.
    let previewURL: String
    let previewWidth: Double
    let previewHeight: Double
    /// Bigger rendition that gets copied (≤ ~5 MB so it pastes everywhere).
    let shareURL: String
    let isSticker: Bool
    /// GIPHY page for the GIF (for "Copy link").
    var pageURL: String? = nil

    var aspect: Double { previewHeight > 0 ? previewWidth / previewHeight : 1 }
}

enum GiphyError: LocalizedError {
    case noKey, noFullAccess, http(Int)
    var errorDescription: String? {
        switch self {
        case .noKey: "Add a free GIPHY key in the Bloop app to search GIFs."
        case .noFullAccess: "GIFs need Full Access: Settings → General → Keyboard → Keyboards → Bloop."
        case .http(let code): code == 403 || code == 401 ? "Your GIPHY key wasn't accepted." : "GIPHY is unavailable (HTTP \(code))."
        }
    }
}

/// GIPHY's official API (https://developers.giphy.com). Needs a free key.
enum GiphyService {
    private static let session: URLSession = {
        let cfg = URLSessionConfiguration.default
        cfg.timeoutIntervalForRequest = 10
        cfg.requestCachePolicy = .returnCacheDataElseLoad
        cfg.urlCache = URLCache(memoryCapacity: 8_000_000, diskCapacity: 60_000_000)
        return URLSession(configuration: cfg)
    }()

    static var hasKey: Bool { !BloopSettings.giphyKey.isEmpty }

    static func trending(stickers: Bool) async throws -> [GIFItem] {
        try await fetch(path: stickers ? "stickers/trending" : "gifs/trending", query: nil, stickers: stickers)
    }

    static func search(_ q: String, stickers: Bool) async throws -> [GIFItem] {
        try await fetch(path: stickers ? "stickers/search" : "gifs/search", query: q, stickers: stickers)
    }

    private static func fetch(path: String, query: String?, stickers: Bool) async throws -> [GIFItem] {
        let key = BloopSettings.giphyKey
        guard !key.isEmpty else { throw GiphyError.noKey }
        var c = URLComponents(string: "https://api.giphy.com/v1/\(path)")!
        var items: [URLQueryItem] = [
            .init(name: "api_key", value: key), .init(name: "limit", value: "30"),
            .init(name: "rating", value: "pg-13"), .init(name: "bundle", value: "messaging_non_clips"),
        ]
        if let query { items.append(.init(name: "q", value: query)) }
        c.queryItems = items
        let (data, resp) = try await session.data(from: c.url!)
        if let http = resp as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            throw GiphyError.http(http.statusCode)
        }
        let json = try JSONSerialization.jsonObject(with: data) as? [String: Any]
        return (json?["data"] as? [[String: Any]] ?? []).compactMap { parse($0, sticker: stickers) }
    }

    private static func parse(_ d: [String: Any], sticker: Bool) -> GIFItem? {
        guard let id = d["id"] as? String, let images = d["images"] as? [String: Any] else { return nil }
        func rendition(_ name: String) -> [String: Any]? { images[name] as? [String: Any] }
        func bytes(_ r: [String: Any]?) -> Int { Int(r?["size"] as? String ?? "") ?? .max }
        // Smallest animated preview that still looks fine in a 2-column grid: the 6 fps
        // "downsampled" rendition is usually far lighter than the full-frame-rate small one.
        let candidates = ["fixed_width_downsampled", "fixed_width_small", "fixed_width"].compactMap(rendition)
        guard let preview = candidates.min(by: { bytes($0) < bytes($1) }),
              let previewURL = preview["url"] as? String else { return nil }
        let share = rendition("downsized_medium") ?? rendition("downsized") ?? rendition("original")
        guard let shareURL = share?["url"] as? String else { return nil }
        func num(_ v: Any?) -> Double { Double(v as? String ?? "") ?? (v as? Double) ?? 0 }
        return GIFItem(id: id, title: d["title"] as? String ?? "", previewURL: previewURL,
                       previewWidth: num(preview["width"]), previewHeight: num(preview["height"]),
                       shareURL: shareURL, isSticker: sticker, pageURL: d["url"] as? String)
    }

    /// Raw GIF bytes for the clipboard (animation kept).
    static func data(for item: GIFItem) async throws -> Data {
        guard let url = URL(string: item.shareURL) else { throw GiphyError.http(0) }
        let (data, resp) = try await session.data(from: url)
        if let http = resp as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            throw GiphyError.http(http.statusCode)
        }
        return data
    }

    /// Preview bytes (cached) for the animated grid.
    static func previewData(_ url: String) async -> Data? {
        guard let u = URL(string: url) else { return nil }
        return try? await session.data(from: u).0
    }
}
