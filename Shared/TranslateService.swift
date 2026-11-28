import Foundation
import FoundationModels
import NaturalLanguage
import Translation
import UIKit

struct TranslateLanguage: Identifiable, Hashable, Sendable {
    /// BCP-47 code ("hi", "zh-Hans", "pt-BR").
    let id: String
    let name: String
    enum Engine: Sendable { case offline, beta, google }
    /// .offline: Apple's on-device translator. .beta: Apple Intelligence (tested, decent).
    /// .google: needs a Google Cloud key (the on-device model can't do these well).
    let engine: Engine
    var offline: Bool { engine == .offline }
}

enum TranslateError: LocalizedError {
    /// Language codes of an offline pair that isn't downloaded yet.
    case needsDownload(from: String, to: String)
    case noFullAccess
    case failed(String)

    var errorDescription: String? {
        switch self {
        case .needsDownload(let from, let to):
            "\(Locale.current.localizedString(forIdentifier: to) ?? to) needs a one-time download to translate offline."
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
    /// What Apple's translator supports (checked on iOS 27.2: 26 languages).
    static let appleCodes: Set<String> = [
        "ar", "da", "de", "en", "es", "fi", "fr", "he", "hi", "id", "it", "ja", "ko", "ms", "nb", "nl",
        "pl", "pt-BR", "pt-PT", "ru", "sv", "th", "tr", "uk", "vi", "zh-Hans", "zh-Hant",
    ]
    /// Apple Intelligence translated these correctly in two on-device test runs over 55 languages
    /// (iOS 27.2). Its other results were inconsistent: wrong language, mixed scripts, nonsense.
    private static let betaCodes = ["af", "ca", "cs", "fa", "ne", "ur"]
    /// Everything else the on-device model garbled (wrong script, wrong language, half English),
    /// so they're offered only with a Google Cloud key.
    private static let googleCodes = [
        "am", "az", "be", "bg", "bn", "bs", "cy", "el", "et", "eu", "fil", "ga", "gl", "gu", "ha", "hr",
        "hu", "hy", "is", "ka", "kk", "km", "kn", "ky", "lo", "lt", "lv", "mk", "ml", "mn", "mr", "my",
        "pa", "ps", "ro", "si", "sk", "sl", "so", "sq", "sr", "sw", "ta", "te", "tg", "uz", "xh", "yo",
        "zu",
    ]

    static let languages: [TranslateLanguage] = {
        func name(_ code: String) -> String { Locale.current.localizedString(forIdentifier: code) ?? code }
        return (appleCodes.map { TranslateLanguage(id: $0, name: name($0), engine: .offline) }
            + betaCodes.map { TranslateLanguage(id: $0, name: name($0), engine: .beta) }
            + googleCodes.map { TranslateLanguage(id: $0, name: name($0), engine: .google) })
            .sorted { $0.name.localizedCompare($1.name) == .orderedAscending }
    }()

    /// Where each language is mainly spoken, so you can search by country or region.
    private static let regions: [String: [String]] = [
        "IN": ["hi", "bn", "ta", "te", "mr", "gu", "kn", "ml", "pa", "ur", "ne", "en"],
        "PK": ["ur", "pa", "en"], "BD": ["bn"], "NP": ["ne"], "LK": ["si", "ta"],
        "US": ["en", "es"], "GB": ["en", "cy", "ga"], "IE": ["ga", "en"], "CA": ["en", "fr"],
        "AU": ["en"], "NZ": ["en"], "ZA": ["af", "zu", "xh", "en"], "NG": ["en", "ha", "yo"],
        "KE": ["sw", "en"], "TZ": ["sw"], "ET": ["am"], "SO": ["so"], "EG": ["ar"], "SA": ["ar"],
        "AE": ["ar", "en"], "MA": ["ar", "fr"], "IL": ["he", "ar"], "IR": ["fa"], "AF": ["ps", "fa"],
        "TR": ["tr"], "ES": ["es", "ca", "eu", "gl"], "MX": ["es"], "AR": ["es"], "CO": ["es"],
        "BR": ["pt-BR"], "PT": ["pt-PT"], "FR": ["fr"], "BE": ["nl", "fr"], "CH": ["de", "fr", "it"],
        "DE": ["de"], "AT": ["de"], "NL": ["nl"], "IT": ["it"], "GR": ["el"], "SE": ["sv"],
        "NO": ["nb"], "DK": ["da"], "FI": ["fi"], "IS": ["is"], "PL": ["pl"], "CZ": ["cs"],
        "SK": ["sk"], "HU": ["hu"], "RO": ["ro"], "BG": ["bg"], "RS": ["sr"], "HR": ["hr"],
        "SI": ["sl"], "BA": ["bs"], "MK": ["mk"], "AL": ["sq"], "LT": ["lt"], "LV": ["lv"],
        "EE": ["et"], "UA": ["uk"], "BY": ["be", "ru"], "RU": ["ru"], "KZ": ["kk", "ru"],
        "UZ": ["uz"], "KG": ["ky"], "TJ": ["tg"], "MN": ["mn"], "GE": ["ka"], "AM": ["hy"],
        "AZ": ["az"], "CN": ["zh-Hans"], "TW": ["zh-Hant"], "HK": ["zh-Hant", "en"],
        "SG": ["en", "zh-Hans", "ms", "ta"], "JP": ["ja"], "KR": ["ko"], "VN": ["vi"], "TH": ["th"],
        "LA": ["lo"], "KH": ["km"], "MM": ["my"], "MY": ["ms"], "ID": ["id"], "PH": ["fil", "en"],
    ]

    /// Languages matching a search by name (in your language or its own), code, or country.
    static func search(_ query: String) -> [TranslateLanguage] {
        let q = query.trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty else { return available }
        let opts: String.CompareOptions = [.caseInsensitive, .diacriticInsensitive]
        func starts(_ s: String) -> Bool { s.range(of: q, options: opts.union(.anchored)) != nil }
        func contains(_ s: String) -> Bool { s.range(of: q, options: opts) != nil }

        var scored: [(TranslateLanguage, Int)] = []
        for lang in available {
            let native = Locale(identifier: lang.id).localizedString(forIdentifier: lang.id) ?? ""
            if starts(lang.name) || starts(native) || lang.id.lowercased() == q.lowercased() {
                scored.append((lang, 0))
            } else if contains(lang.name) || contains(native) {
                scored.append((lang, 1))
            }
        }
        // Country / region names ("India", "Brazil", "Hong Kong").
        for (region, codes) in regions {
            let regionName = Locale.current.localizedString(forRegionCode: region) ?? region
            guard starts(regionName) || region.lowercased() == q.lowercased() else { continue }
            for (i, code) in codes.enumerated() {
                if let lang = available.first(where: { $0.id == code }), !scored.contains(where: { $0.0 == lang }) {
                    scored.append((lang, 2 + i))
                }
            }
        }
        return scored.sorted { $0.1 != $1.1 ? $0.1 < $1.1 : $0.0.name < $1.0.name }.map(\.0)
    }

    static func name(_ code: String) -> String {
        languages.first { $0.id == code }?.name ?? Locale.current.localizedString(forIdentifier: code) ?? code
    }

    /// Languages Apple's on-device translator supports on this device (BCP-47 codes).
    nonisolated static func appleTranslationCodes() async -> [String] {
        let availability = LanguageAvailability()
        return await availability.supportedLanguages.map(\.minimalIdentifier)
    }

    static var googleEnabled: Bool { !BloopSettings.googleTranslateKey.isEmpty }

    /// Offline + Beta always; the Google-only ones once you've added a Google key.
    static var available: [TranslateLanguage] {
        if googleEnabled { return languages }
        // Beta languages are translated by Apple Intelligence, so they need it to be available.
        let aiReady = AIService.support == .available
        return languages.filter { $0.engine == .offline || ($0.engine == .beta && aiReady) }
    }

    /// Short label for the picker ("Offline" / "Beta"), nil when Google handles everything.
    static func tag(for lang: TranslateLanguage) -> String? {
        if googleEnabled { return nil }
        return lang.engine == .offline ? "Offline" : "Beta"
    }

    static func isOffline(_ code: String) -> Bool { appleCodes.contains(code) }

    /// The language you mostly type in (first preferred language, usually English).
    static var homeLanguage: String {
        let code = Locale.Language(identifier: Locale.preferredLanguages.first ?? "en").languageCode?.identifier ?? "en"
        return code
    }

    /// Best guess at the language of `text`.
    ///
    /// The recognizer alone misreads short English ("hi" scores 80% Catalan), and its "hints"
    /// option overpowers real text, so:
    /// 1. If every word is a real English word, it's English.
    /// 2. Otherwise trust the recognizer when it's reasonably sure.
    /// 3. Otherwise fall back to your main language.
    static func detect(_ text: String) -> String {
        let r = NLLanguageRecognizer()
        r.processString(text)
        let hypotheses = r.languageHypotheses(withMaximum: 2)
        let best = hypotheses.max(by: { $0.value < $1.value })
        // Non-Latin scripts (Hindi, Arabic, Chinese…) are unambiguous.
        if let best, best.value > 0.8, !text.contains(where: { $0.isASCII && $0.isLetter }) {
            return code(for: best.key)
        }
        if allEnglishWords(text) { return "en" }
        if let best, best.value >= 0.5 { return code(for: best.key) }
        return homeLanguage
    }

    private static let englishChecker = UITextChecker()

    private static func allEnglishWords(_ text: String) -> Bool {
        let words = text.split(whereSeparator: { !$0.isLetter && $0 != "'" })
        guard !words.isEmpty else { return false }
        let ns = text as NSString
        let miss = englishChecker.rangeOfMisspelledWord(in: text, range: NSRange(location: 0, length: ns.length),
                                                        startingAt: 0, wrap: false, language: "en_US")
        return miss.location == NSNotFound
    }

    private static func code(for lang: NLLanguage) -> String {
        switch lang {
        case .simplifiedChinese: "zh-Hans"
        case .traditionalChinese: "zh-Hant"
        case .portuguese: "pt-BR"
        case .norwegian: "nb"
        default: lang.rawValue
        }
    }

    // MARK: Download choices

    /// Pairs you chose "Not now" for (remembered, so you're asked once).
    static func declinedDownload(_ from: String, _ to: String) -> Bool {
        BloopSettings.declinedTranslationDownloads.contains("\(from)>\(to)")
    }

    static func declineDownload(_ from: String, _ to: String) {
        var set = Set(BloopSettings.declinedTranslationDownloads)
        set.insert("\(from)>\(to)")
        BloopSettings.declinedTranslationDownloads = Array(set)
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
        let src = detected.isEmpty ? homeLanguage : detected
        if src == target || src.hasPrefix(target) || target.hasPrefix(src) {
            return Result(text: text, detectedSource: src)
        }
        // Both languages offline-capable → Apple's translator; otherwise Apple Intelligence.
        if isOffline(normalized(src)), isOffline(target) {
            do {
                return Result(text: try await apple(text, from: normalized(src), to: target), detectedSource: src)
            } catch TranslateError.needsDownload(let f, let t) {
                // Never download on our own: ask first. If you said "Not now" for this pair,
                // use Apple Intelligence instead.
                if declinedDownload(f, t), let ai = try? await appleIntelligence(text, from: src, to: target) {
                    return Result(text: ai, detectedSource: src)
                }
                throw TranslateError.needsDownload(from: f, to: t)
            } catch {
                if let ai = try? await appleIntelligence(text, from: src, to: target) {
                    return Result(text: ai, detectedSource: src)
                }
                throw error
            }
        }
        do {
            return Result(text: try await appleIntelligence(text, from: src, to: target), detectedSource: src)
        } catch {
            throw TranslateError.failed("\(name(target)) needs Apple Intelligence (or a Google key in the Bloop app).")
        }
    }

    /// Maps detector codes onto the translator's ("zh" → "zh-Hans", "pt" → "pt-BR").
    private static func normalized(_ code: String) -> String {
        switch code {
        case "zh": "zh-Hans"
        case "pt": "pt-BR"
        case "no": "nb"
        default: code
        }
    }

    // MARK: Apple Translation


    private static func apple(_ text: String, from source: String, to target: String) async throws -> String {
        let s = Locale.Language(identifier: source), t = Locale.Language(identifier: target)
        let status = await LanguageAvailability().status(from: s, to: t)
        guard status == .installed else {
            throw TranslateError.needsDownload(from: source, to: target)
        }
        // A fresh session per call (typing is debounced, so this is cheap enough).
        let session = TranslationSession(installedSource: s, target: t)
        return try await session.translate(text).targetText
    }

    // MARK: Apple Intelligence fallback

    /// The language's name in English plus its own name, which helps the model ("Filipino (Filipino)").
    private static func promptName(_ code: String) -> String {
        let english = Locale(identifier: "en").localizedString(forIdentifier: code) ?? code
        let native = Locale(identifier: code).localizedString(forIdentifier: code) ?? ""
        return native.isEmpty || native == english ? english : "\(english) (\(native))"
    }

    private static func appleIntelligence(_ text: String, from source: String, to target: String) async throws -> String {
        guard AIService.onDeviceUnavailableReason == nil else { throw TranslateError.failed("Unavailable") }
        let from = promptName(source), to = promptName(target)
        let attempts = [
            "Translate from \(from) into \(to):\n\(text)",
            // Stricter second try: the model sometimes just tidies up the original.
            "Rewrite the following \(from) text in the \(to) language. Every word of your answer must be \(to), not \(from). Output only the \(to) text.\n\n\(text)",
        ]
        for prompt in attempts {
            let session = LanguageModelSession(instructions: "You are a translator. You output only the translation in the requested language, nothing else.")
            let r = try await session.respond(to: prompt, options: GenerationOptions(temperature: 0.2, maximumResponseTokens: 400))
            let out = r.content.trimmingCharacters(in: .whitespacesAndNewlines)
            if !looksUntranslated(out, input: text, source: source, target: target) { return out }
        }
        throw TranslateError.failed("Apple Intelligence can't translate into \(name(target)) yet. Add a Google key in the Bloop app for this language.")
    }

    // MARK: Script check

    /// Unicode ranges of the script each language is written in.
    private static let scripts: [String: [ClosedRange<UInt32>]] = {
        let latin: [ClosedRange<UInt32>] = [0x41...0x24F, 0x1E00...0x1EFF]
        let cyrillic: [ClosedRange<UInt32>] = [0x400...0x52F]
        let arabic: [ClosedRange<UInt32>] = [0x600...0x6FF, 0x750...0x77F, 0xFB50...0xFDFF, 0xFE70...0xFEFF]
        var map: [String: [ClosedRange<UInt32>]] = [:]
        for c in ["af", "az", "bs", "ca", "cs", "cy", "et", "eu", "fil", "ga", "gl", "ha", "hr", "hu", "is",
                  "lt", "lv", "ro", "sk", "sl", "so", "sq", "sw", "uz", "xh", "yo", "zu"] { map[c] = latin }
        for c in ["be", "bg", "kk", "ky", "mk", "mn", "sr", "tg"] { map[c] = cyrillic }
        for c in ["fa", "ps", "ur"] { map[c] = arabic }
        map["mr"] = [0x900...0x97F]; map["ne"] = [0x900...0x97F]; map["bn"] = [0x980...0x9FF]
        map["pa"] = [0xA00...0xA7F]; map["gu"] = [0xA80...0xAFF]; map["ta"] = [0xB80...0xBFF]
        map["te"] = [0xC00...0xC7F]; map["kn"] = [0xC80...0xCFF]; map["ml"] = [0xD00...0xD7F]
        map["si"] = [0xD80...0xDFF]; map["lo"] = [0xE80...0xEFF]; map["my"] = [0x1000...0x109F]
        map["ka"] = [0x10A0...0x10FF]; map["am"] = [0x1200...0x139F]; map["km"] = [0x1780...0x17FF]
        map["hy"] = [0x530...0x58F]; map["el"] = [0x370...0x3FF]
        return map
    }()

    /// Share of letters written in the target language's script (1 when we don't know the script).
    static func scriptMatch(_ text: String, target: String) -> Double {
        guard let ranges = scripts[target] else { return 1 }
        let letters = text.unicodeScalars.filter { $0.properties.isAlphabetic }
        guard !letters.isEmpty else { return 0 }
        let hits = letters.filter { s in ranges.contains { $0.contains(s.value) } }.count
        return Double(hits) / Double(letters.count)
    }

    /// True when the "translation" is really the original (same words, or still in the source language).
    static func looksUntranslated(_ output: String, input: String, source: String, target: String) -> Bool {
        // Mixed or wrong scripts (Chinese inside Kannada, Russian for Armenian…) aren't translations.
        if scriptMatch(output, target: target) < 0.95 { return true }
        func letters(_ s: String) -> String { s.lowercased().filter(\.isLetter) }
        if output.isEmpty || letters(output) == letters(input) { return true }
        let r = NLLanguageRecognizer()
        r.processString(output)
        guard let (lang, p) = r.languageHypotheses(withMaximum: 1).first else { return false }
        let src = source.split(separator: "-").first.map(String.init) ?? source
        let tgt = target.split(separator: "-").first.map(String.init) ?? target
        return lang.rawValue == src && lang.rawValue != tgt && p > 0.8 && letters(output).count > 6
    }

    // MARK: Google Cloud Translation (optional, bring your own key)

    private static func google(_ text: String, source: String, target: String) async throws -> Result {
        var c = URLComponents(string: "https://translation.googleapis.com/language/translate/v2")!
        c.queryItems = [URLQueryItem(name: "key", value: BloopSettings.googleTranslateKey)]
        var req = URLRequest(url: c.url!, timeoutInterval: 8)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        // Lets you restrict the key to Bloop's bundle IDs in Google Cloud ("iOS apps" restriction).
        if let bundle = Bundle.main.bundleIdentifier {
            req.setValue(bundle, forHTTPHeaderField: "X-Ios-Bundle-Identifier")
        }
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
