import FoundationModels
import SwiftUI
import Translation

@main
struct BloopApp: App {
    var body: some Scene {
        WindowGroup {
            ContentView()
                .task { await Self.selfTestIfRequested() }
        }
    }

    /// Debug aid: launch with `-aiSelfTest` to run one AI request and log the result.
    private static func selfTestIfRequested() async {
        #if DEBUG
        // `-dumpSwipeSamples` prints the glide swipes the keyboard saved (Keyboard/SwipeSamples.swift).
        if ProcessInfo.processInfo.arguments.contains("-dumpSwipeSamples"),
           let url = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: BloopSettings.appGroup)?
            .appendingPathComponent("swipes.txt") {
            print("[swipes-begin]")
            print((try? String(contentsOf: url, encoding: .utf8)) ?? "(no samples)")
            print("[swipes-end]")
        }
        if ProcessInfo.processInfo.arguments.contains("-languageQualitySelfTest") {
            // Round trip: English → language → English, and compare meaning (word overlap).
            let sentences = ["I will call you tomorrow morning.", "The weather is very nice today."]
            func words(_ s: String) -> Set<String> {
                Set(s.lowercased().split(whereSeparator: { !$0.isLetter }).map(String.init))
                    .subtracting(["the", "a", "an", "is", "to", "you", "i", "will", "very"])
            }
            var pass: [String] = []
            for lang in TranslateService.languages where !lang.offline {
                var scores: [Double] = []
                var sample = ""
                for s in sentences {
                    do {
                        let there = try await TranslateService.translate(s, from: "en", to: lang.id, hasFullAccess: false)
                        let back = try await TranslateService.translate(there.text, from: lang.id, to: "en", hasFullAccess: false)
                        let a = words(s), b = words(back.text)
                        scores.append(Double(a.intersection(b).count) / Double(max(a.union(b).count, 1)))
                        if sample.isEmpty { sample = "\(there.text) ⇒ \(back.text)" }
                    } catch {
                        scores.append(0)
                    }
                }
                let avg = scores.reduce(0, +) / Double(scores.count)
                let ok = avg >= 0.45
                if ok { pass.append(lang.id) }
                print("[selftest] quality", ok ? "PASS" : "FAIL", lang.id, String(format: "%.2f", avg), sample.prefix(90))
            }
            print("[selftest] quality pass=\(pass.joined(separator: ","))")
            return
        }
        if ProcessInfo.processInfo.arguments.contains("-betaLanguagesSelfTest") {
            let sample = "Good morning, I will call you tomorrow."
            var ok: [String] = [], bad: [String] = []
            for lang in TranslateService.languages where lang.engine == .beta {
                do {
                    let r = try await TranslateService.translate(sample, from: "en", to: lang.id, hasFullAccess: false)
                    ok.append(lang.id)
                    print("[selftest] beta OK", lang.id, ":", r.text.prefix(60))
                } catch {
                    bad.append(lang.id)
                    print("[selftest] beta FAIL", lang.id)
                }
            }
            print("[selftest] beta summary ok=\(ok.joined(separator: ",")) bad=\(bad.joined(separator: ","))")
            return
        }
        if ProcessInfo.processInfo.arguments.contains("-googleSearchSelfTest") {
            print("[selftest] serpapi key set:", SerpApi.enabled)
            do {
                let web = try await WebSearch.search(ProcessInfo.processInfo.environment["BLOOP_QUERY"] ?? "eiffel tower height")
                print("[selftest] google web:", web.count, web.prefix(3).map { "\($0.source): \($0.title)" })
                let q = ProcessInfo.processInfo.environment["BLOOP_QUERY"] ?? "golden retriever"
                do {
                    let imgs2 = try await ImageSearch.search(q)
                    print("[selftest] images for", q, ":", imgs2.count, imgs2.first?.thumbnailURL.prefix(80) ?? "-")
                } catch {
                    print("[selftest] images error for", q, ":", String(describing: error), error.localizedDescription)
                }
                let imgs = try await ImageSearch.search("golden retriever")
                print("[selftest] google images:", imgs.count, imgs.first?.source ?? "-")
            } catch {
                print("[selftest] google error:", error.localizedDescription)
            }
            return
        }
        if ProcessInfo.processInfo.arguments.contains("-gifSelfTest") {
            print("[selftest] giphy key set:", GiphyService.hasKey)
            do {
                let trending = try await GiphyService.trending(stickers: false)
                print("[selftest] gif trending:", trending.count, trending.first?.title ?? "-")
                let search = try await GiphyService.search("happy dance", stickers: false)
                print("[selftest] gif search:", search.count, search.first?.title ?? "-")
                let stickers = try await GiphyService.search("thumbs up", stickers: true)
                print("[selftest] sticker search:", stickers.count)
                var total = 0
                for item in search { total += await GiphyService.previewData(item.previewURL)?.count ?? 0 }
                print("[selftest] previews total:", total / 1024, "KB for", search.count)
                if let first = search.first {
                    let data = try await GiphyService.data(for: first)
                    let header = String(decoding: data.prefix(6), as: UTF8.self)
                    print("[selftest] gif download:", data.count, "bytes, header", header)
                    let preview = await GiphyService.previewData(first.previewURL)
                    print("[selftest] preview:", preview?.count ?? 0, "bytes", first.previewWidth, "x", first.previewHeight)
                }
            } catch {
                print("[selftest] gif error:", error.localizedDescription)
            }
            return
        }
        if ProcessInfo.processInfo.arguments.contains("-imageSearchSelfTest") {
            do {
                let images = try await ImageSearch.search("golden retriever")
                print("[selftest] images:", images.count, "first:", images.first?.source ?? "-", images.first?.imageURL ?? "-")
                if let first = images.first {
                    let (data, uti) = try await ImageSearch.clipboardData(for: first)
                    print("[selftest] clipboard data:", data.count, "bytes", uti)
                }
            } catch {
                print("[selftest] image search error:", error.localizedDescription)
            }
            return
        }
        if ProcessInfo.processInfo.arguments.contains("-languagesSelfTest") {
            let apple = await TranslateService.appleTranslationCodes().sorted()
            print("[selftest] translation languages (\(apple.count)):", apple.joined(separator: " "))
            let ai = SystemLanguageModel.default.supportedLanguages.map(\.minimalIdentifier).sorted()
            print("[selftest] apple intelligence languages (\(ai.count)):", ai.joined(separator: " "))
            for q in ["hin", "हिन्दी", "españ", "India", "Brazil", "hong", "port", "tam"] {
                print("[selftest] language search:", q, "→", TranslateService.search(q).prefix(6).map(\.name).joined(separator: ", "))
            }
            for t in ["hi", "ok", "hello", "good morning", "see you", "hola", "merci", "ciao amico", "Ich bin müde", "hello how are you", "Hello, how are you today?", "can you send me the file", "Bonjour, comment ça va ?", "नमस्ते आप कैसे हैं"] {
                print("[selftest] detect:", t, "→", TranslateService.detect(t))
            }
            return
        }
        if ProcessInfo.processInfo.arguments.contains("-translateSelfTest") {
            print("[selftest] engine:", TranslateService.googleEnabled ? "Google" : "Apple")
            for target in ["hi", "ta", "es"] {
                do {
                    let r = try await TranslateService.translate("Hello, how are you today?", from: "",
                                                                 to: target, hasFullAccess: true)
                    print("[selftest] translate:", r.detectedSource, "→", target, ":", r.text)
                } catch {
                    print("[selftest] translate error:", target, error.localizedDescription)
                }
            }
            return
        }
        guard ProcessInfo.processInfo.arguments.contains("-aiSelfTest") else { return }
        print("[selftest] model setting:", BloopSettings.aiModel.rawValue,
              "on-device reason:", AIService.onDeviceUnavailableReason ?? "available", "support:", AIService.support)
        do {
            for try await partial in AIService.stream(.ask("What's the capital of France?")) {
                print("[selftest] partial:", partial)
            }
            print("[selftest] done")
        } catch {
            print("[selftest] error:", error)
        }
        #endif
    }
}

struct ContentView: View {
    @AppStorage("aiModel", store: BloopSettings.defaults) private var aiModel = AIModelChoice.onDevice.rawValue
    @AppStorage("braveSearchKey", store: BloopSettings.defaults) private var braveKey = ""
    @AppStorage(BloopSettings.Key.giphyKey, store: BloopSettings.defaults) private var giphyKey = ""
    @AppStorage(BloopSettings.Key.serpApiKey, store: BloopSettings.defaults) private var serpApiKey = ""

    @State private var tryText = ""
    @FocusState private var tryFocused: Bool
    @State private var learnedCount = BloopSettings.learnedWords.count
    @Environment(\.openURL) private var openURL

    @AppStorage(BloopSettings.Key.theme, store: BloopSettings.defaults) private var themeID = KeyboardTheme.systemID
    @AppStorage(BloopSettings.Key.haptics, store: BloopSettings.defaults) private var haptics = HapticStrength.medium.rawValue
    @AppStorage(BloopSettings.Key.suggestionEngine, store: BloopSettings.defaults) private var suggestionEngine = SuggestionSource.bloop.rawValue

    var body: some View {
        NavigationStack {
            List {
                header

                Section {
                    TextField("Tap here, then switch to Bloop with \(Image(systemName: "globe"))", text: $tryText, axis: .vertical)
                        .lineLimit(2...5)
                        .focused($tryFocused)
                        .task { focusForDemoIfRequested() }
                } header: {
                    Text("Try it")
                }

                Section {
                    NavigationLink { page("Set up", setupPage) } label: {
                        SettingsRow("Set up Bloop", icon: "keyboard.badge.ellipsis",
                                    value: "3 steps")
                    }
                }

                Section {
                    topicLink("Appearance", icon: "paintpalette.fill", value: themeName,
                              topics: [.appearance], tryIt: true)
                    topicLink("Typing", icon: "character.cursor.ibeam", value: engineName,
                              topics: [.suggestions, .textCorrection, .glideTyping])
                    topicLink("Keys", icon: "keyboard.fill", topics: [.keys])
                    NavigationLink { hapticsPage } label: {
                        SettingsRow("Haptics", icon: "hand.tap.fill", value: hapticsSummary)
                    }
                    topicLink("Clipboard", icon: "doc.on.clipboard.fill", topics: [.clipboard])
                }

                Section {
                    NavigationLink { page("Apple Intelligence", aiSection) } label: {
                        SettingsRow("Apple Intelligence", icon: "sparkles", value: aiStatus)
                    }
                    NavigationLink { page("Translate", TranslateSection()) } label: {
                        SettingsRow("Translate", icon: "translate")
                    }
                    NavigationLink { page("Web search", searchSection) } label: {
                        SettingsRow("Web search", icon: "magnifyingglass",
                                    value: serpApiKey.isEmpty ? nil : "Google")
                    }
                    NavigationLink { page("GIFs", gifSection) } label: {
                        SettingsRow("GIFs", icon: "photo.stack.fill",
                                    value: giphyKey.isEmpty ? "Add key" : nil)
                    }
                }

                Section {
                    NavigationLink { page("Dictionary", dictionarySection) } label: {
                        SettingsRow("Dictionary", icon: "book.closed.fill",
                                    value: "\(learnedCount) words")
                    }
                } footer: {
                    footer
                }
            }
            .navigationTitle("Bloop")
            .readableWidth()
        }
        // Minimal black and white: controls follow the text colour instead of blue/green.
        .tint(.primary)
        .toggleStyle(MonoToggleStyle())
    }

    // MARK: Home pieces

    private var header: some View {
        Section {
            HStack(spacing: 14) {
                Image("Logo")
                    .resizable()
                    .frame(width: 60, height: 60)
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .shadow(color: .black.opacity(0.15), radius: 4, y: 2)
                VStack(alignment: .leading, spacing: 3) {
                    Text("Your keyboard, upgraded")
                        .font(.headline)
                    Text("Glide typing, AI, search and GIFs, with haptics you can feel.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.vertical, 4)
            .listRowBackground(Color.clear)
            .listRowInsets(EdgeInsets(top: 0, leading: 4, bottom: 0, trailing: 4))
        }
    }

    private var footer: some View {
        VStack(spacing: 6) {
            Text("Bloop is free and open source. Made by Hozefa Khety.")
            Link("View on GitHub", destination: URL(string: "https://github.com/SoSerious194/bloop")!)
        }
        .font(.footnote)
        .frame(maxWidth: .infinity)
        .multilineTextAlignment(.center)
        .padding(.top, 24)
    }

    @AppStorage(BloopSettings.Key.hapticStyle, store: BloopSettings.defaults) private var hapticStyle = HapticStyle.crisp.rawValue

    @State private var pageTryText = ""

    /// A field on a settings page for trying changes on the keyboard as you make them.
    private var tryItSection: some View {
        Section {
            TextField("Type here with Bloop to try it", text: $pageTryText)
        } header: {
            Text("Try it")
        } footer: {
            Text("Keep the keyboard open while you change settings; it updates right away.")
        }
    }

    /// Feel and strength, with a field to type in so you can feel changes right away.
    private var hapticsPage: some View {
        Form {
            tryItSection
            BloopSettingsSections(topics: [.haptics], onChange: { BloopSettings.notifyChanged() },
                                  onHapticChange: { HapticPreview.play() })
        }
        .scrollDismissesKeyboard(.never)
        .navigationTitle("Haptics")
        .readableWidth()
    }

    private var hapticsSummary: String {
        let strength = HapticStrength(rawValue: haptics) ?? .medium
        guard strength != .off else { return "Off" }
        return "\((HapticStyle(rawValue: hapticStyle) ?? .crisp).label) · \(strength.label)"
    }

    private var themeName: String {
        KeyboardTheme.gallery.first { $0.id == themeID }?.name ?? "Auto"
    }

    private var engineName: String {
        (SuggestionSource(rawValue: suggestionEngine) ?? .bloop).label
    }

    private var aiStatus: String {
        switch AIService.support {
        case .available: "Ready"
        case .needsSetup: "Off"
        case .unsupported: "Not supported"
        }
    }

    /// A row that opens one or more groups of keyboard settings on their own page.
    private func topicLink(_ title: String, icon: String, value: String? = nil,
                           topics: [SettingsTopic], tryIt: Bool = false) -> some View {
        NavigationLink {
            Form {
                if tryIt { tryItSection }
                BloopSettingsSections(topics: topics, onChange: { BloopSettings.notifyChanged() },
                                      onHapticChange: { HapticPreview.play() },
                                      allowsCustomColor: true)
            }
            .scrollDismissesKeyboard(.never)
            .navigationTitle(title)
            .readableWidth()
        } label: {
            SettingsRow(title, icon: icon, value: value)
        }
    }

    /// A settings page built from app sections.
    private func page<Content: View>(_ title: String, _ content: Content) -> some View {
        Form { content }
            .navigationTitle(title)
            .readableWidth()
    }

    private var setupPage: some View {
        Group {
            setupSection
            Section {
                Label("What you type stays on your iPhone. Text only leaves it when you search, look up GIFs or use Google Translate.",
                      systemImage: "lock.fill")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var dictionarySection: some View {
        Section {
            LabeledContent("Learned words", value: "\(learnedCount)")
            Button("Forget learned words & predictions", role: .destructive) {
                BloopSettings.learnedWords = [:]
                BloopSettings.typedWords = [:]
                BloopSettings.learnedBigrams = [:]
                BloopSettings.wordUsage = [:]
                learnedCount = 0
            }
        } footer: {
            Text("Words you keep after undoing an autocorrect become swipeable. The words you use most, and what you type after what, move up in suggestions. Stored only on this iPhone. The keyboard picks up a reset the next time it opens.")
        }
    }

    /// Debug aid: `-demoKeyboard [text]` focuses the Try-it field (optionally pre-filled)
    /// so the keyboard shows up for screenshots.
    private func focusForDemoIfRequested() {
        #if DEBUG
        let args = ProcessInfo.processInfo.arguments
        guard let i = args.firstIndex(of: "-demoKeyboard") else { return }
        if i + 1 < args.count, !args[i + 1].hasPrefix("-") { tryText = args[i + 1] }
        tryFocused = true
        #endif
    }

    private var setupSection: some View {
        Section {
            VStack(alignment: .leading, spacing: 10) {
                step(1, "Open **Settings → General → Keyboard → Keyboards → Add New Keyboard** and pick **Bloop**.")
                step(2, "Tap **Bloop** and turn on **Allow Full Access**. iOS needs it for haptics and web search. Nothing you type leaves your phone unless you search.")
                step(3, "In any text field, hold \(Image(systemName: "globe")) and choose Bloop.")
            }
            .padding(.vertical, 4)
            Button {
                if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
            } label: {
                Label("Open Settings", systemImage: "gear")
            }
        }
    }

    private func step(_ n: Int, _ text: LocalizedStringKey) -> some View {
        HStack(alignment: .top, spacing: 10) {
            // Number in the background colour on a text-coloured circle, so it reads in both
            // light and dark mode.
            Text("\(n)")
                .font(.caption.bold())
                .foregroundStyle(Color(uiColor: .systemBackground))
                .frame(width: 22, height: 22)
                .background(Circle().fill(Color.primary))
            Text(text).font(.subheadline)
        }
    }

    private var aiSection: some View {
        Section {
            if AIModelChoice.privateCloudSupported {
                Picker("Model", selection: $aiModel) {
                    ForEach(AIModelChoice.allCases) { Text($0.label).tag($0.rawValue) }
                }
            }
            switch AIService.support {
            case .available:
                Label("Apple Intelligence is ready", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
                NavigationLink("Test a question") { AskTestView() }
                NavigationLink {
                    QuickActionsPage()
                } label: {
                    LabeledContent("Quick actions", value: "\(QuickAction.enabled.count) on")
                }
            case .needsSetup(let reason):
                Label(reason, systemImage: "exclamationmark.triangle").font(.footnote).foregroundStyle(.orange)
            case .unsupported:
                Label("This iPhone doesn't support Apple Intelligence, so Bloop's AI features (Ask, quick actions and Beta translate languages) are hidden. Everything else works.",
                      systemImage: "info.circle")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        } footer: {
            Text("Tap \(Image(systemName: "sparkles")) on the keyboard to ask anything, or use quick actions (Fix grammar, Rewrite, Shorter…) on what you've typed. Answers come from Apple's on-device model: free, private and offline.")
        }
    }

    private var gifSection: some View {
        Section {
            SecureField("GIPHY API key", text: $giphyKey)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
            Link("Get a free key at developers.giphy.com", destination: URL(string: "https://developers.giphy.com/dashboard/")!)
        } footer: {
            Text("Tap GIF on the keyboard for trending GIFs, stickers and search. On GIPHY's site, create an app and choose API (not SDK). Tapping a GIF copies it so you can paste it. Powered by GIPHY.")
        }
    }

    private var searchSection: some View {
        Section {
            SecureField("SerpApi key (Google results)", text: $serpApiKey)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
            Link("Get a free SerpApi key (250 searches a month)", destination: URL(string: "https://serpapi.com/manage-api-key")!)
            SecureField("Brave Search API key (optional)", text: $braveKey)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
        } footer: {
            Text("With a SerpApi key, web and image search show Google's results (each search uses one of your 250 free monthly searches; repeating a search within an hour is free). Without it, results come from Wikipedia and DuckDuckGo (or Brave with a key), and images from Openverse.")
        }
    }
}

/// Choose which quick-action chips show under "Ask anything…" and in what order.
struct QuickActionsPage: View {
    @State private var actions = QuickAction.ordered
    @State private var switches = BloopSettings.quickActionSwitches

    var body: some View {
        List {
            Section {
                ForEach(actions) { action in
                    Toggle(isOn: Binding(
                        get: { switches[action.id] ?? action.onByDefault },
                        set: { on in
                            switches[action.id] = on
                            BloopSettings.quickActionSwitches = switches
                            BloopSettings.notifyChanged()
                        })) {
                        Label(action.title, systemImage: action.icon)
                    }
                }
                .onMove { from, to in
                    actions.move(fromOffsets: from, toOffset: to)
                    BloopSettings.quickActionOrder = actions.map(\.id)
                    BloopSettings.notifyChanged()
                }
            } footer: {
                Text("Switch an action on to show it on the keyboard. Drag \(Image(systemName: "line.3.horizontal")) to change the order. Open the AI field with \(Image(systemName: "sparkles")) after typing something to see them.")
            }
        }
        // Always show the drag handles; the switches still work.
        .environment(\.editMode, .constant(.active))
        .navigationTitle("Quick actions")
        .readableWidth()
        .tint(.primary)
        .toggleStyle(MonoToggleStyle())
    }
}

struct AskTestView: View {
    @State private var question = "What's the capital of Australia?"
    @State private var answer = ""
    @State private var working = false

    var body: some View {
        Form {
            TextField("Question", text: $question, axis: .vertical)
            Button(working ? "Thinking…" : "Ask") {
                working = true
                answer = ""
                Task {
                    do {
                        for try await partial in AIService.stream(.ask(question)) { answer = partial }
                    } catch {
                        answer = "Error: \(error.localizedDescription)"
                    }
                    working = false
                }
            }
            .disabled(working || question.isEmpty)
            if !answer.isEmpty { Text(answer) }
        }
        .navigationTitle("Test Apple Intelligence")
        .readableWidth()
    }
}

enum HapticPreview {
    /// Plays a short burst in the saved feel and strength, so you can feel the typing rhythm.
    static func play() {
        let strength = BloopSettings.hapticStrength
        guard strength != .off else { return }
        let feel = HapticFeel.key(BloopSettings.hapticStyle, strength: strength)
        let base: CGFloat = switch strength {
        case .light: 0.55
        case .medium: 0.75
        default: 1.0
        }
        let intensity = min(1, base * feel.scale)
        let main = UIImpactFeedbackGenerator(style: feel.style)
        let echo = feel.echo.map { UIImpactFeedbackGenerator(style: $0.style) }
        main.prepare()
        echo?.prepare()
        for i in 0..<4 {
            let t = Double(i) * 0.12
            DispatchQueue.main.asyncAfter(deadline: .now() + t) { main.impactOccurred(intensity: intensity) }
            if let e = feel.echo, let echo {
                DispatchQueue.main.asyncAfter(deadline: .now() + t + e.delay) {
                    echo.impactOccurred(intensity: intensity * e.scale)
                }
            }
        }
    }
}


/// Pick languages, download them for offline translation, or add a Google key.
struct TranslateSection: View {
    @AppStorage(BloopSettings.Key.translateSource, store: BloopSettings.defaults) private var source = ""
    @AppStorage(BloopSettings.Key.translateTarget, store: BloopSettings.defaults) private var target = ""
    @AppStorage(BloopSettings.Key.googleTranslateKey, store: BloopSettings.defaults) private var googleKey = ""
    @State private var downloadConfig: TranslationSession.Configuration?
    @State private var status: LanguageAvailability.Status?
    /// The language pair `status` belongs to. Form rows come and go as you scroll, which
    /// re-runs `.task`; re-checking (and flashing a spinner) each time changed the row's
    /// height mid-scroll and made the page jump.
    @State private var statusPair: String?

    /// Apple needs an explicit source; "Detect" downloads from English.
    private var downloadSource: String { source.isEmpty ? "en" : source }

    var body: some View {
        Section {
            Picker("From", selection: $source) {
                Text("Detect language").tag("")
                ForEach(TranslateService.available) { Text($0.name).tag($0.id) }
            }
            Picker("To", selection: $target) {
                Text("Choose…").tag("")
                ForEach(TranslateService.available) { Text($0.name).tag($0.id) }
            }
            if googleKey.isEmpty, !target.isEmpty,
               !TranslateService.isOffline(target) || !TranslateService.isOffline(downloadSource) {
                Label("\(TranslateService.name(target)) is translated by Apple Intelligence (beta)",
                      systemImage: "sparkles")
                    .foregroundStyle(.secondary)
            } else if googleKey.isEmpty, !target.isEmpty {
                switch status {
                case .installed?:
                    Label("\(TranslateService.name(downloadSource)) → \(TranslateService.name(target)) works offline",
                          systemImage: "checkmark.circle.fill").foregroundStyle(.green)
                case .supported?:
                    Button {
                        downloadConfig = .init(source: Locale.Language(identifier: downloadSource),
                                               target: Locale.Language(identifier: target))
                    } label: {
                        Label("Download \(TranslateService.name(downloadSource)) → \(TranslateService.name(target))",
                              systemImage: "arrow.down.circle")
                    }
                case .unsupported?:
                    Label("Apple can't translate this pair offline; Apple Intelligence will (beta).", systemImage: "sparkles")
                        .foregroundStyle(.orange)
                case nil:
                    ProgressView()
                @unknown default:
                    EmptyView()
                }
            }
            SecureField("Google Cloud Translation API key (optional)", text: $googleKey)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
        } footer: {
            Text("Tap the translate button on the keyboard, type in any language, and the translation appears as you type. Offline languages (26) use Apple's translator: free and private once downloaded. Beta languages (Afrikaans, Catalan, Czech, Nepali, Persian, Urdu) use Apple Intelligence on-device. Add a Google Cloud API key to unlock about 50 more, including Tamil, Telugu, Bengali, Marathi, Gujarati, Punjabi, Urdu and Filipino (Google bills your Cloud account and the text goes to Google).")
        }
        .task(id: "\(downloadSource)>\(target)") { await refreshStatus() }
        .translationTask(downloadConfig) { session in
            // The session is only used here, on this task; the system owns its lifetime.
            nonisolated(unsafe) let session = session
            try? await session.prepareTranslation()   // shows Apple's download prompt
            await MainActor.run { downloadConfig = nil }
            await refreshStatus(force: true)
        }
    }

    private func refreshStatus(force: Bool = false) async {
        guard !target.isEmpty else { return }
        let pair = "\(downloadSource)>\(target)"
        guard force || pair != statusPair || status == nil else { return }
        if pair != statusPair { status = nil }   // spinner only when the languages changed
        let new = await LanguageAvailability().status(from: Locale.Language(identifier: downloadSource),
                                                      to: Locale.Language(identifier: target))
        guard !Task.isCancelled else { return }
        statusPair = pair
        if new != status { status = new }
    }
}

/// Keeps forms at a comfortable reading width on wide screens (iPad, iPhone Duo unfolded),
/// centering them instead of stretching every row edge to edge. Follows the window's own
/// width, so it adapts as the window resizes or the phone folds.
private struct ReadableWidth: ViewModifier {
    var maxWidth: CGFloat = 700
    @State private var width: CGFloat = 0

    func body(content: Content) -> some View {
        content
            .contentMargins(.horizontal, width > maxWidth + 60 ? (width - maxWidth) / 2 : 20, for: .scrollContent)
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
    }
}

extension View {
    func readableWidth() -> some View { modifier(ReadableWidth()) }
}

/// A settings row: a monochrome icon tile (black on light, white on dark), a title and an
/// optional value.
struct SettingsRow: View {
    let title: String
    let icon: String
    var value: String?

    init(_ title: String, icon: String, value: String? = nil) {
        self.title = title
        self.icon = icon
        self.value = value
    }

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(Color(uiColor: .systemBackground))
                .frame(width: 30, height: 30)
                .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(Color.primary))
            Text(title)
            Spacer(minLength: 8)
            if let value {
                Text(value)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
    }
}

/// A black-and-white switch. The system switch always draws a white knob, which vanishes on
/// a white track in dark mode; this one draws the knob in the background colour when on
/// (white on black in light mode, black on white in dark mode).
struct MonoToggleStyle: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack {
            configuration.label
            Spacer(minLength: 12)
            ZStack(alignment: configuration.isOn ? .trailing : .leading) {
                Capsule()
                    .fill(configuration.isOn ? Color.primary : Color(uiColor: .systemFill))
                Circle()
                    .fill(configuration.isOn ? Color(uiColor: .systemBackground) : Color.white)
                    .shadow(color: .black.opacity(0.15), radius: 2, y: 1)
                    .padding(3)
            }
            .frame(width: 56, height: 32)
            .animation(.snappy(duration: 0.2), value: configuration.isOn)
        }
        .contentShape(Rectangle())
        .onTapGesture { configuration.isOn.toggle() }
        // VoiceOver and other assistive tech still see a regular switch.
        .accessibilityRepresentation {
            Toggle(isOn: configuration.$isOn) { configuration.label }
        }
    }
}
