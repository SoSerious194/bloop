import SwiftUI

@main
struct TactileApp: App {
    var body: some Scene {
        WindowGroup { ContentView() }
    }
}

struct ContentView: View {
    @AppStorage("hapticStrength", store: TactileSettings.defaults) private var haptics = HapticStrength.medium.rawValue
    @AppStorage("swipeHapticTicks", store: TactileSettings.defaults) private var swipeTicks = true
    @AppStorage("swipeTyping", store: TactileSettings.defaults) private var swipe = true
    @AppStorage("autocorrect", store: TactileSettings.defaults) private var autocorrect = true
    @AppStorage("autoCapitalize", store: TactileSettings.defaults) private var autocap = true
    @AppStorage("doubleSpacePeriod", store: TactileSettings.defaults) private var doubleSpace = true
    @AppStorage("keyPopups", store: TactileSettings.defaults) private var popups = true
    @AppStorage("aiModel", store: TactileSettings.defaults) private var aiModel = AIModelChoice.onDevice.rawValue
    @AppStorage("braveSearchKey", store: TactileSettings.defaults) private var braveKey = ""

    @State private var tryText = ""
    @State private var learnedCount = TactileSettings.learnedWords.count
    @Environment(\.openURL) private var openURL

    var body: some View {
        NavigationStack {
            Form {
                setupSection
                Section("Try it") {
                    TextField("Tap here, then switch to Tactile with 🌐", text: $tryText, axis: .vertical)
                        .lineLimit(3...6)
                }
                hapticsSection
                typingSection
                aiSection
                searchSection
                Section {
                    LabeledContent("Learned words", value: "\(learnedCount)")
                    Button("Forget learned words", role: .destructive) {
                        TactileSettings.learnedWords = [:]
                        learnedCount = 0
                    }
                } footer: {
                    Text("Words you keep after undoing an autocorrect are remembered and become swipeable. Stored only on this iPhone.")
                }
            }
            .navigationTitle("Tactile")
        }
    }

    private var setupSection: some View {
        Section {
            VStack(alignment: .leading, spacing: 10) {
                step(1, "Open **Settings → General → Keyboard → Keyboards → Add New Keyboard** and pick **Tactile**.")
                step(2, "Tap **Tactile** and turn on **Allow Full Access**. iOS needs it for haptics and web search. Nothing you type leaves your phone unless you search.")
                step(3, "In any text field, hold 🌐 and choose Tactile.")
            }
            .padding(.vertical, 4)
            Button {
                if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
            } label: {
                Label("Open Settings", systemImage: "gear")
            }
        } header: {
            Text("Set up")
        }
    }

    private func step(_ n: Int, _ text: LocalizedStringKey) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Text("\(n)")
                .font(.caption.bold())
                .foregroundStyle(.white)
                .frame(width: 22, height: 22)
                .background(Circle().fill(.tint))
            Text(text).font(.subheadline)
        }
    }

    private var hapticsSection: some View {
        Section {
            Picker("Strength", selection: $haptics) {
                ForEach(HapticStrength.allCases) { Text($0.label).tag($0.rawValue) }
            }
            .pickerStyle(.segmented)
            .onChange(of: haptics) { _, new in
                HapticPreview.play(HapticStrength(rawValue: new) ?? .medium)
            }
            Toggle("Ticks while swiping", isOn: $swipeTicks)
            Button("Feel it") { HapticPreview.play(HapticStrength(rawValue: haptics) ?? .medium) }
        } header: {
            Text("Haptics")
        } footer: {
            Text("Every key gives a crisp tick on touch-down, the space-bar cursor and backspace repeat click in steps, and swipes have a light texture. Key sounds are always off.")
        }
    }

    private var typingSection: some View {
        Section("Typing") {
            Toggle("Swipe typing", isOn: $swipe)
            Toggle("Autocorrect", isOn: $autocorrect)
            Toggle("Auto-capitalization", isOn: $autocap)
            Toggle("“.” shortcut (double space)", isOn: $doubleSpace)
            Toggle("Key popups", isOn: $popups)
        }
    }

    private var aiSection: some View {
        Section {
            Picker("Model", selection: $aiModel) {
                ForEach(AIModelChoice.allCases) { Text($0.label).tag($0.rawValue) }
            }
            if let reason = AIService.onDeviceUnavailableReason {
                Label(reason, systemImage: "exclamationmark.triangle").font(.footnote).foregroundStyle(.orange)
            } else {
                Label("Apple Intelligence is ready", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
            }
            NavigationLink("Test a question") { AskTestView() }
        } header: {
            Text("Apple Intelligence")
        } footer: {
            Text("Tap ✨ on the keyboard to ask anything, or use quick actions (Fix grammar, Rewrite, Shorter…) on what you've typed. On-device answers are free and private. Private Cloud uses Apple's larger model. It's also free, but your developer account needs Apple's Private Cloud Compute entitlement, and if it's unavailable Tactile falls back to on-device.")
        }
    }

    private var searchSection: some View {
        Section {
            SecureField("Brave Search API key (optional)", text: $braveKey)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
            Link("Get a free key", destination: URL(string: "https://brave.com/search/api/")!)
        } header: {
            Text("Web search")
        } footer: {
            Text("Tap 🔍 on the keyboard. Without a key, results come from Wikipedia and DuckDuckGo Instant Answers. With a Brave key you get full web results. Either way, Apple Intelligence writes a short overview.")
        }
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
                        answer = "⚠️ \(error.localizedDescription)"
                    }
                    working = false
                }
            }
            .disabled(working || question.isEmpty)
            if !answer.isEmpty { Text(answer) }
        }
        .navigationTitle("Test Apple Intelligence")
    }
}

enum HapticPreview {
    static func play(_ s: HapticStrength) {
        guard s != .off else { return }
        let style: UIImpactFeedbackGenerator.FeedbackStyle = s == .max ? .heavy : (s == .light ? .light : .rigid)
        let intensity: CGFloat = switch s {
        case .light: 0.55
        case .medium: 0.75
        default: 1.0
        }
        let g = UIImpactFeedbackGenerator(style: style)
        g.prepare()
        // A short burst so you can feel the typing rhythm.
        for i in 0..<4 {
            DispatchQueue.main.asyncAfter(deadline: .now() + Double(i) * 0.09) { g.impactOccurred(intensity: intensity) }
        }
    }
}
