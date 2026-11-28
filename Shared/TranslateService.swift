import Foundation
import FoundationModels
import NaturalLanguage
import Translation

struct TranslateLanguage: Identifiable, Hashable, Sendable {
    /// BCP-47 code ("hi", "zh-Hans", "pt-BR").
    let id: String
    let name: String
    /// Only Google Cloud Translation offers it (Apple's engine doesn't).
    let googleOnly: Bool
}

enum TranslateError: LocalizedError {
    case needsDownload(String, String)
    case noFullAccess
    case failed(String)

    var errorDescription: String? {
        switch self {
        case .needsDownload(let from, let to):
            "Download \(from) → \(to) in the Bloop app to translate offline."
        case .noFullAccess:
            "Turn on Full Access to use Google Translate."
        case .failed(let why):
            why
        }
    }
}

/// Translation, best engine first:
/// 1. Google Cloud Translation, only if you added an API key (needs Full Access).
/// 2. Apple's on-device Translation framework (free, offline, private) for downloaded languages.
/// 3. Apple Intelligence as a fallback when the language pack isn't downloaded yet.
@MainActor
enum TranslateService {
    static let languages: [TranslateLanguage] = {
        let apple = ["ar", "zh-Hans", "zh-Hant", "nl", "en", "fr", "de", "hi", "id", "it", "ja", "ko",
                     "pl", "pt-BR", "ru", "es", "th", "tr", "uk", "vi"]
        let googleExtra = ["bn", "gu", "kn", "ml", "mr", "ne", "pa", "ta", "te", "ur", "fa", "he", "el",
                           "sv", "da", "no", "fi", "cs", "ro", "hu", "ms", "fil", "sw"]
        func name(_ code: String) -> String {
            Locale.current.localizedString(forIdentifier: code) ?? code
        }
        return (apple.map { TranslateLanguage(id: $0, name: name($0), googleOnly: false) }
            + googleExtra.map { TranslateLanguage(id: $0, name: name($0), googleOnly: true) })
            .sorted { $0.name < $1.name }
    }()

    static func name(_ code: String) -> String {
        languages.first { $0.id == code }?.name ?? Locale.current.localizedString(forIdentifier: code) ?? code
    }

    static var googleEnabled: Bool { !BloopSettings.googleTranslateKey.isEmpty }

    /// Languages to offer: Google's extras only when a Google key is set.
    static var available: [TranslateLanguage] {
        googleEnabled ? languages : languages.filter { !$0.googleOnly }
    }

    /// Best guess at the language of `text` ("" if unsure).
    static func detect(_ text: String) -> String {
        let r = NLLanguageRecognizer()
        r.processString(text)
        guard let lang = r.dominantLanguage else { return "" }
        switch lang {
        case .simplifiedChinese: return "zh-Hans"
        case .traditionalChinese: return "zh-Hant"
        case .portuguese: return "pt-BR"
        default: return lang.rawValue
        }
    }

    struct Result: Sendable {
        let text: String
        let detectedSource: String
    }

    /// `source` "" means detect automatically.
    static func translate(_ text: String, from source: String, to target: String,
                          hasFullAccess: Bool) async throws -> Result {
        let detected = source.isEmpty ? detect(text) : source
        if googleEnabled {
            guard hasFullAccess else { throw TranslateError.noFullAccess }
            return try await google(text, source: source, target: target)
        }
        let src = detected.isEmpty ? "en" : detected
        if src == target || src.hasPrefix(target) || target.hasPrefix(src) {
            return Result(text: text, detectedSource: src)
        }
        do {
            return Result(text: try await apple(text, from: src, to: target), detectedSource: src)
        } catch let e as TranslateError {
            // Pack not downloaded: fall back to Apple Intelligence if it's available.
            if let ai = try? await appleIntelligence(text, to: target) { return Result(text: ai, detectedSource: src) }
            throw e
        }
    }

    // MARK: Apple Translation


    private static func apple(_ text: String, from source: String, to target: String) async throws -> String {
        let s = Locale.Language(identifier: source), t = Locale.Language(identifier: target)
        let status = await LanguageAvailability().status(from: s, to: t)
        guard status == .installed else {
            throw TranslateError.needsDownload(name(source), name(target))
        }
        // A fresh session per call (typing is debounced, so this is cheap enough).
        let session = TranslationSession(installedSource: s, target: t)
        return try await session.translate(text).targetText
    }

    // MARK: Apple Intelligence fallback

    private static func appleIntelligence(_ text: String, to target: String) async throws -> String {
        guard AIService.onDeviceUnavailableReason == nil else { throw TranslateError.failed("Unavailable") }
        let session = LanguageModelSession(instructions: "You translate text. Output only the translation, nothing else.")
        let r = try await session.respond(to: "Translate into \(name(target)):\n\(text)",
                                          options: GenerationOptions(temperature: 0.2, maximumResponseTokens: 400))
        return r.content.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    // MARK: Google Cloud Translation (optional, bring your own key)

    private static func google(_ text: String, source: String, target: String) async throws -> Result {
        var c = URLComponents(string: "https://translation.googleapis.com/language/translate/v2")!
        c.queryItems = [URLQueryItem(name: "key", value: BloopSettings.googleTranslateKey)]
        var req = URLRequest(url: c.url!, timeoutInterval: 8)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        var body: [String: String] = ["q": text, "target": target, "format": "text"]
        if !source.isEmpty { body["source"] = source }
        req.httpBody = try JSONSerialization.data(withJSONObject: body)
        let (data, resp) = try await URLSession.shared.data(for: req)
        let json = try JSONSerialization.jsonObject(with: data) as? [String: Any]
        if let http = resp as? HTTPURLResponse, http.statusCode != 200 {
            let msg = (json?["error"] as? [String: Any])?["message"] as? String ?? "HTTP \(http.statusCode)"
            throw TranslateError.failed("Google Translate: \(msg)")
        }
        let first = ((json?["data"] as? [String: Any])?["translations"] as? [[String: Any]])?.first
        guard let out = first?["translatedText"] as? String else { throw TranslateError.failed("No translation") }
        return Result(text: out, detectedSource: first?["detectedSourceLanguage"] as? String ?? source)
    }
}
