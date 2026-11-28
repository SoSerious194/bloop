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
        case .noFullAccess: "Web search needs Full Access. Turn it on in Settings → General → Keyboard → Keyboards → Tactile."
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
        cfg.httpAdditionalHeaders = ["User-Agent": "TactileKeyboard/1.0 (iOS keyboard)"]
        return URLSession(configuration: cfg)
    }()

    static func search(_ query: String) async throws -> [SearchResult] {
        let key = TactileSettings.braveSearchKey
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

    /// A URL that opens the full search in a browser.
    static func browserURL(for query: String) -> URL? {
        var c = URLComponents(string: "https://duckduckgo.com/")
        c?.queryItems = [URLQueryItem(name: "q", value: query)]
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
