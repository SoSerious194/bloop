import Foundation

struct SearchResult: Identifiable, Hashable, Sendable {
    var id: String { url }
    let title: String
    let url: String
    let snippet: String
    let source: String
}

enum WebSearchError: LocalizedError {
    case noFullAccess, noResults, http(Int)
    var errorDescription: String? {
        switch self {
        case .noFullAccess: "Web search needs Full Access. Turn it on in Settings → General → Keyboard → Keyboards → Bloop."
        case .noResults: "No results found."
        case .http(let code): "Search failed (HTTP \(code))."
        }
    }
}

/// Free web search using official APIs only — no scraping:
/// • Brave Search API (best results; free tier needs a key you paste in the app)
/// • Otherwise DuckDuckGo Instant Answers + Wikipedia search (no key needed)
enum WebSearch {
    private static let session: URLSession = {
        let cfg = URLSessionConfiguration.ephemeral
        cfg.timeoutIntervalForRequest = 8
        cfg.httpAdditionalHeaders = ["User-Agent": "BloopKeyboard/1.0 (iOS keyboard)"]
        return URLSession(configuration: cfg)
    }()

    static func search(_ query: String) async throws -> [SearchResult] {
        if SerpApi.enabled {
            // Google results; surface SerpApi problems (bad key, quota) instead of silently switching.
            return try await SerpApi.web(query)
        }
        let key = BloopSettings.braveSearchKey
        if !key.isEmpty, let brave = try? await brave(query, key: key), !brave.isEmpty {
            return brave
        }
        async let ddg = (try? duckDuckGoInstant(query)) ?? []
        async let wiki = (try? wikipedia(query)) ?? []
        var seen = Set<String>()
        let merged = (await ddg + wiki).filter { seen.insert($0.url).inserted }
        if merged.isEmpty { throw WebSearchError.noResults }
        return Array(merged.prefix(8))
    }

    /// Google search for the query (copied for pasting into Safari; keyboards can't open links).
    static func browserURL(for query: String, images: Bool = false) -> URL? {
        var c = URLComponents(string: "https://www.google.com/search")
        c?.queryItems = [URLQueryItem(name: "q", value: query)] + (images ? [URLQueryItem(name: "udm", value: "2")] : [])
        return c?.url
    }

    // MARK: Providers

    private static func getJSON(_ url: URL, headers: [String: String] = [:]) async throws -> Any {
        var req = URLRequest(url: url)
        headers.forEach { req.setValue($1, forHTTPHeaderField: $0) }
        let (data, resp) = try await session.data(for: req)
        if let http = resp as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            throw WebSearchError.http(http.statusCode)
        }
        return try JSONSerialization.jsonObject(with: data)
    }

    private static func brave(_ q: String, key: String) async throws -> [SearchResult] {
        var c = URLComponents(string: "https://api.search.brave.com/res/v1/web/search")!
        c.queryItems = [.init(name: "q", value: q), .init(name: "count", value: "8")]
        let json = try await getJSON(c.url!, headers: ["X-Subscription-Token": key, "Accept": "application/json"])
        let results = ((json as? [String: Any])?["web"] as? [String: Any])?["results"] as? [[String: Any]] ?? []
        return results.compactMap { r in
            guard let title = r["title"] as? String, let url = r["url"] as? String else { return nil }
            return SearchResult(title: clean(title), url: url,
                                snippet: clean(r["description"] as? String ?? ""), source: host(url))
        }
    }

    private static func duckDuckGoInstant(_ q: String) async throws -> [SearchResult] {
        var c = URLComponents(string: "https://api.duckduckgo.com/")!
        c.queryItems = [.init(name: "q", value: q), .init(name: "format", value: "json"),
                        .init(name: "no_html", value: "1"), .init(name: "skip_disambig", value: "1")]
        guard let json = try await getJSON(c.url!) as? [String: Any] else { return [] }
        var out: [SearchResult] = []
        if let answer = json["Answer"] as? String, !answer.isEmpty {
            out.append(SearchResult(title: "Instant answer", url: browserURL(for: q)?.absoluteString ?? "",
                                    snippet: answer, source: "DuckDuckGo"))
        }
        if let text = json["AbstractText"] as? String, !text.isEmpty,
           let url = json["AbstractURL"] as? String {
            out.append(SearchResult(title: json["Heading"] as? String ?? q, url: url,
                                    snippet: text, source: json["AbstractSource"] as? String ?? host(url)))
        }
        if let def = json["Definition"] as? String, !def.isEmpty, let url = json["DefinitionURL"] as? String {
            out.append(SearchResult(title: "Definition", url: url, snippet: def, source: host(url)))
        }
        let related = json["RelatedTopics"] as? [[String: Any]] ?? []
        for t in related.prefix(4) {
            if let text = t["Text"] as? String, let url = t["FirstURL"] as? String {
                out.append(SearchResult(title: String(text.prefix(70)), url: url, snippet: text, source: host(url)))
            }
        }
        return out
    }

    private static func wikipedia(_ q: String) async throws -> [SearchResult] {
        var c = URLComponents(string: "https://en.wikipedia.org/w/rest.php/v1/search/page")!
        c.queryItems = [.init(name: "q", value: q), .init(name: "limit", value: "5")]
        let pages = (try await getJSON(c.url!) as? [String: Any])?["pages"] as? [[String: Any]] ?? []
        return pages.compactMap { p in
            guard let title = p["title"] as? String, let key = p["key"] as? String else { return nil }
            let desc = p["description"] as? String
            let excerpt = clean(p["excerpt"] as? String ?? "")
            let snippet = [desc, excerpt].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " — ")
            let path = key.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? key
            return SearchResult(title: title, url: "https://en.wikipedia.org/wiki/\(path)",
                                snippet: snippet, source: "Wikipedia")
        }
    }

    // MARK: Helpers

    private static func host(_ url: String) -> String {
        URL(string: url)?.host()?.replacingOccurrences(of: "www.", with: "") ?? ""
    }

    /// Strips HTML tags and decodes the few entities these APIs return.
    static func clean(_ s: String) -> String {
        var t = s.replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
        for (k, v) in ["&quot;": "\"", "&amp;": "&", "&lt;": "<", "&gt;": ">", "&nbsp;": " "] {
            t = t.replacingOccurrences(of: k, with: v)
        }
        // Numeric entities: &#39; &#039; &#x27;
        while let r = t.range(of: "&#(x?)([0-9a-fA-F]+);", options: .regularExpression) {
            let body = t[r].dropFirst(2).dropLast()
            let value = body.hasPrefix("x") ? UInt32(body.dropFirst(), radix: 16) : UInt32(body)
            t.replaceSubrange(r, with: value.flatMap(Unicode.Scalar.init).map { String(Character($0)) } ?? "")
        }
        return t.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

// MARK: - Image search

struct ImageResult: Identifiable, Hashable, Sendable {
    var id: String { imageURL }
    let title: String
    let thumbnailURL: String
    let imageURL: String
    let pageURL: String
    let source: String
}

/// Free image search through official APIs (no scraping):
/// • Brave Image Search when you've added a Brave key (full web results)
/// • Otherwise Openverse (openly licensed images), then Wikimedia Commons as a fallback
enum ImageSearch {
    private static let session: URLSession = {
        let cfg = URLSessionConfiguration.ephemeral
        cfg.timeoutIntervalForRequest = 10
        cfg.httpAdditionalHeaders = ["User-Agent": "BloopKeyboard/1.0 (iOS keyboard)"]
        return URLSession(configuration: cfg)
    }()

    static func search(_ query: String) async throws -> [ImageResult] {
        try await searchDetailed(query).results
    }

    struct Outcome: Sendable {
        let results: [ImageResult]
        /// Where the images came from ("Google Images", "Openverse"…).
        let provider: String
        /// Set when Google Images failed and free sources were used instead.
        let note: String?
    }

    static func searchDetailed(_ query: String) async throws -> Outcome {
        var note: String?
        if SerpApi.enabled {
            do {
                return Outcome(results: try await SerpApi.images(query), provider: "Google Images", note: nil)
            } catch let e as SerpApi.Failure {
                throw e   // bad key or monthly limit: say so rather than switching quietly
            } catch {
                note = "Google Images didn't respond (\(Self.describe(error))), so these are from free sources."
            }
        }
        let key = BloopSettings.braveSearchKey
        if !key.isEmpty, let r = try? await brave(query, key: key), !r.isEmpty {
            return Outcome(results: r, provider: "Brave", note: note)
        }
        if let r = try? await openverse(query), !r.isEmpty { return Outcome(results: r, provider: "Openverse", note: note) }
        let r = try await commons(query)
        if r.isEmpty { throw WebSearchError.noResults }
        return Outcome(results: r, provider: "Wikimedia Commons", note: note)
    }

    /// Short, human reason for a network failure.
    static func describe(_ error: Error) -> String {
        if let u = error as? URLError {
            switch u.code {
            case .timedOut: return "it took too long"
            case .notConnectedToInternet, .networkConnectionLost: return "no internet connection"
            default: return "network error \(u.code.rawValue)"
            }
        }
        return error.localizedDescription
    }

    private static func json(_ url: URL, headers: [String: String] = [:]) async throws -> [String: Any] {
        var req = URLRequest(url: url)
        headers.forEach { req.setValue($1, forHTTPHeaderField: $0) }
        let (data, resp) = try await session.data(for: req)
        if let http = resp as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            throw WebSearchError.http(http.statusCode)
        }
        return (try JSONSerialization.jsonObject(with: data) as? [String: Any]) ?? [:]
    }

    private static func brave(_ q: String, key: String) async throws -> [ImageResult] {
        var c = URLComponents(string: "https://api.search.brave.com/res/v1/images/search")!
        c.queryItems = [.init(name: "q", value: q), .init(name: "count", value: "30"), .init(name: "safesearch", value: "strict")]
        let j = try await json(c.url!, headers: ["X-Subscription-Token": key, "Accept": "application/json"])
        return (j["results"] as? [[String: Any]] ?? []).compactMap { r in
            guard let thumb = (r["thumbnail"] as? [String: Any])?["src"] as? String,
                  let full = (r["properties"] as? [String: Any])?["url"] as? String else { return nil }
            let page = r["url"] as? String ?? full
            return ImageResult(title: WebSearch.clean(r["title"] as? String ?? ""), thumbnailURL: thumb,
                               imageURL: full, pageURL: page, source: r["source"] as? String ?? URL(string: page)?.host() ?? "")
        }
    }

    private static func openverse(_ q: String) async throws -> [ImageResult] {
        var c = URLComponents(string: "https://api.openverse.org/v1/images/")!
        // Anonymous requests may ask for at most 20 results.
        c.queryItems = [.init(name: "q", value: q), .init(name: "page_size", value: "20"), .init(name: "mature", value: "false")]
        let j = try await json(c.url!)
        return (j["results"] as? [[String: Any]] ?? []).compactMap { r in
            guard let full = r["url"] as? String, let thumb = r["thumbnail"] as? String else { return nil }
            return ImageResult(title: r["title"] as? String ?? "", thumbnailURL: thumb, imageURL: full,
                               pageURL: r["foreign_landing_url"] as? String ?? full,
                               source: (r["source"] as? String ?? "openverse").capitalized)
        }
    }

    private static func commons(_ q: String) async throws -> [ImageResult] {
        var c = URLComponents(string: "https://commons.wikimedia.org/w/api.php")!
        c.queryItems = [
            .init(name: "action", value: "query"), .init(name: "generator", value: "search"),
            .init(name: "gsrnamespace", value: "6"), .init(name: "gsrsearch", value: q),
            .init(name: "gsrlimit", value: "30"), .init(name: "prop", value: "imageinfo"),
            .init(name: "iiprop", value: "url|mime"), .init(name: "iiurlwidth", value: "300"),
            .init(name: "format", value: "json"),
        ]
        let j = try await json(c.url!)
        let pages = ((j["query"] as? [String: Any])?["pages"] as? [String: [String: Any]] ?? [:])
            .values.sorted { ($0["index"] as? Int ?? 0) < ($1["index"] as? Int ?? 0) }
        return pages.compactMap { p in
            guard let info = (p["imageinfo"] as? [[String: Any]])?.first,
                  let mime = info["mime"] as? String, mime.hasPrefix("image/"), mime != "image/svg+xml",
                  let thumb = info["thumburl"] as? String, let full = info["url"] as? String else { return nil }
            let title = (p["title"] as? String ?? "").replacingOccurrences(of: "File:", with: "")
            return ImageResult(title: title, thumbnailURL: thumb, imageURL: full,
                               pageURL: info["descriptionurl"] as? String ?? full, source: "Wikimedia Commons")
        }
    }

    /// Downloads an image for the clipboard: keeps PNG/JPEG/GIF bytes as-is (GIFs stay animated);
    /// very large or other formats are downscaled to a JPEG without a full decode.
    static func clipboardData(for result: ImageResult) async throws -> (data: Data, uti: String) {
        guard let url = URL(string: result.imageURL) else { throw WebSearchError.noResults }
        var (data, resp) = try await session.data(from: url)
        if (resp as? HTTPURLResponse)?.statusCode ?? 200 >= 400 || data.isEmpty,
           let thumb = URL(string: result.thumbnailURL) {
            (data, resp) = try await session.data(from: thumb)   // fall back to the preview size
        }
        let mime = (resp as? HTTPURLResponse)?.mimeType ?? ""
        let small = data.count < 6_000_000
        switch mime {
        case "image/png" where small: return (data, "public.png")
        case "image/jpeg" where small: return (data, "public.jpeg")
        case "image/gif" where data.count < 10_000_000: return (data, "com.compuserve.gif")
        default:
            guard let jpeg = ClipboardStore.downscaledJPEG(data, maxPixels: 2048) else {
                throw WebSearchError.noResults
            }
            return (jpeg, "public.jpeg")
        }
    }
}


// MARK: - Google results via SerpApi

/// Google web and Google Images results through SerpApi (serpapi.com), using your key.
/// Google no longer offers a search API to new apps, so this is how Bloop gets Google results.
enum SerpApi {
    static var enabled: Bool { !BloopSettings.serpApiKey.isEmpty }

    private static let session: URLSession = {
        let cfg = URLSessionConfiguration.ephemeral
        // Google Images through SerpApi can take several seconds for a fresh search.
        cfg.timeoutIntervalForRequest = 25
        return URLSession(configuration: cfg)
    }()

    enum Failure: LocalizedError {
        case message(String)
        var errorDescription: String? { if case .message(let m) = self { m } else { nil } }
    }

    private static func call(_ params: [String: String]) async throws -> [String: Any] {
        var c = URLComponents(string: "https://serpapi.com/search.json")!
        c.queryItems = (params.merging(["api_key": BloopSettings.serpApiKey]) { a, _ in a })
            .map { URLQueryItem(name: $0.key, value: $0.value) }
        let (data, resp) = try await session.data(from: c.url!)
        let json = (try? JSONSerialization.jsonObject(with: data) as? [String: Any]) ?? [:]
        if let err = json["error"] as? String {
            let lower = err.lowercased()
            if lower.contains("invalid api key") { throw Failure.message("Your SerpApi key wasn't accepted.") }
            if lower.contains("run out") || lower.contains("limit") {
                throw Failure.message("You've used this month's free Google searches (SerpApi).")
            }
            if lower.contains("hasn't returned any results") { throw WebSearchError.noResults }
            throw Failure.message("Google search failed: \(err)")
        }
        if let http = resp as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            throw WebSearchError.http(http.statusCode)
        }
        return json
    }

    static func web(_ q: String) async throws -> [SearchResult] {
        let j = try await call(["engine": "google", "q": q, "num": "10", "safe": "active"])
        var out: [SearchResult] = []
        // Google's quick answer, when it has one.
        if let box = j["answer_box"] as? [String: Any] {
            let answer = (box["answer"] as? String) ?? (box["snippet"] as? String) ?? (box["result"] as? String)
            if let answer, !answer.isEmpty {
                let link = box["link"] as? String ?? WebSearch.browserURL(for: q)?.absoluteString ?? ""
                out.append(SearchResult(title: box["title"] as? String ?? "Answer", url: link, snippet: answer, source: "Google"))
            }
        }
        if out.isEmpty, let kg = j["knowledge_graph"] as? [String: Any],
           let desc = kg["description"] as? String, !desc.isEmpty {
            let link = (kg["source"] as? [String: Any])?["link"] as? String ?? WebSearch.browserURL(for: q)?.absoluteString ?? ""
            out.append(SearchResult(title: kg["title"] as? String ?? q, url: link, snippet: desc, source: "Google"))
        }
        for r in j["organic_results"] as? [[String: Any]] ?? [] {
            guard let title = r["title"] as? String, let link = r["link"] as? String else { continue }
            let host = URL(string: link)?.host()?.replacingOccurrences(of: "www.", with: "") ?? ""
            out.append(SearchResult(title: title, url: link, snippet: r["snippet"] as? String ?? "",
                                    source: r["source"] as? String ?? host))
        }
        if out.isEmpty { throw WebSearchError.noResults }
        return out
    }

    static func images(_ q: String) async throws -> [ImageResult] {
        let j = try await call(["engine": "google_images", "q": q, "safe": "active"])
        let results = (j["images_results"] as? [[String: Any]] ?? []).prefix(30).compactMap { r -> ImageResult? in
            guard let thumb = r["thumbnail"] as? String, let full = r["original"] as? String else { return nil }
            return ImageResult(title: r["title"] as? String ?? "", thumbnailURL: thumb, imageURL: full,
                               pageURL: r["link"] as? String ?? full, source: r["source"] as? String ?? "Google")
        }
        if results.isEmpty { throw WebSearchError.noResults }
        return Array(results)
    }
}
