import SwiftUI
import Translation

// MARK: - Top bar (suggestions ⟷ AI / search field)

struct TopBarView: View {
    @Bindable var model: AssistantModel

    var body: some View {
        let t = model.theme
        VStack(spacing: 0) {
            Group {
                switch model.mode {
                case .typing: suggestionRow
                case .composing(let k), .showing(let k): fieldRow(k)
                case .settings: settingsHeader
                case .emoji: emojiHeader
                case .clipboard: clipboardHeader
                case .languages(let source): languagesHeader(source: source)
                case .gif: gifHeader
                }
            }
            .padding(.top, model.barLift)
            .frame(height: model.barHeight)
            if case .composing = model.mode {
                Color.clear.frame(height: AssistantModel.fieldGap)
            }
            if case .composing(let kind) = model.mode, kind == .ask || kind == .search {
                composeAuxRow(kind).frame(height: 38)
            }
            if case .composing(.gif) = model.mode {
                gifLiveRow.frame(height: 96)
            }
            if case .composing(.language) = model.mode {
                languageResultsRow.frame(height: 46)
            }
            if case .composing(.emoji) = model.mode {
                emojiResultsRow.frame(height: 46)
            }
            if case .composing(.translate) = model.mode {
                languageRow.frame(height: 38)
                if let offer = model.downloadOffer { downloadPrompt(offer).frame(height: 40) }
                if let error = model.translateError {
                    Text(error)
                        .font(.caption)
                        .foregroundStyle(.orange)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                        .padding(.horizontal, 14)
                        .frame(maxWidth: .infinity, minHeight: 28, alignment: .leading)
                }
            }
        }
        .foregroundStyle(t.swiftUIText)
        // iOS 26 draws a soft blur where scroll views meet an edge; in a keyboard it reads as a
        // shadow over the chips/suggestions, so it's off for every scroll view in here.
        .scrollEdgeEffectHidden(true, for: .all)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        // Runs only after you tap Download (downloadConfig stays nil otherwise).
        .translationTask(model.downloadConfig) { session in
            nonisolated(unsafe) let session = session
            let ok: Bool
            do { try await session.prepareTranslation(); ok = true } catch { ok = false }
            await MainActor.run { model.onDownloadFinished(ok) }
        }
        .background(Color.clear)
    }

    /// Typing layout once the field has any text, so the row doesn't jump back to the full
    /// toolbar every time you press space. The full toolbar shows only while the field is empty.
    private var showsSuggestions: Bool {
        model.clipboardFresh
            || (model.showSuggestionStrip && (!model.suggestions.isEmpty || model.fieldHasText))
    }

    private enum BarLayout { case idle, typing, expanded }

    private var barLayout: BarLayout {
        guard showsSuggestions else { return .idle }
        return model.toolbarExpanded ? .expanded : .typing
    }

    /// • Idle (empty field): all six tools spread across the row.
    /// • Typing: AI on the left, suggestions in the middle, the other tools tucked behind an
    ///   arrow on the right.
    /// • Expanded (arrow tapped): suggestions fade out and the tools slide back in.
    private var suggestionRow: some View {
        let layout = barLayout
        return HStack(spacing: 0) {
            if model.aiSupport != .unsupported {
                toolbarIcon("sparkles", label: "Ask AI", compact: layout == .typing, highlighted: true) { model.onOpen(.ask) }
            }
            if layout == .typing {
                suggestionsContent
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .transition(.opacity.combined(with: .scale(scale: 0.97)))
            } else {
                // Equal gaps between icon edges (icons differ in width, so equal-width cells
                // looked uneven). The tools slide in from the right.
                Group {
                    Spacer(minLength: 0)
                    toolbarIcon("magnifyingglass", label: "Search the web", compact: false) { model.onOpen(.search) }
                    Spacer(minLength: 0)
                    toolbarIcon("gearshape", label: "Keyboard settings", compact: false) { model.onOpenSettings() }
                    Spacer(minLength: 0)
                    toolbarIcon("translate", label: "Translate", compact: false) { model.onOpenTranslate() }
                    Spacer(minLength: 0)
                    toolbarIcon("doc.on.clipboard", label: "Clipboard", compact: false) { model.onOpenClipboard() }
                    Spacer(minLength: 0)
                    gifButton(compact: false)
                    if layout == .expanded { Spacer(minLength: 0) }
                }
                .transition(.move(edge: .trailing).combined(with: .opacity))
            }
            if layout != .idle {
                Button { model.toolbarExpanded.toggle() } label: {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(model.theme.swiftUISecondary)
                        .rotationEffect(.degrees(layout == .expanded ? 180 : 0))
                        .padding(.horizontal, layout == .expanded ? 8 : 12)
                        .frame(maxHeight: .infinity)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(layout == .expanded ? "Show suggestions" : "Show tools")
                .transition(.move(edge: .trailing).combined(with: .opacity))
            }
        }
        .padding(.horizontal, layout == .typing ? 4 : 10)
        .clipped()
        .animation(.spring(response: 0.38, dampingFraction: 0.86), value: layout)
        .overlay {
            if model.mode == .typing, let msg = model.flashMessage {
                Text(msg)
                    .font(.footnote.weight(.semibold))
                    .padding(.horizontal, 12).padding(.vertical, 6)
                    .background(Capsule().fill(model.theme.swiftUIKey))
                    .transition(.opacity)
            }
        }
        .animation(.easeOut(duration: 0.2), value: model.flashMessage)
    }

    @ViewBuilder private var suggestionsContent: some View {
        HStack(spacing: 0) {
            if model.clipboardFresh { pasteChip }
            if model.showSuggestionStrip {
                let shown = model.clipboardFresh ? Array(model.suggestions.prefix(1)) : model.suggestions
                ForEach(Array(shown.enumerated()), id: \.element.id) { i, s in
                    if i > 0 || model.clipboardFresh { divider }
                    Button { model.onSuggestion(s) } label: {
                        Text(s.isLiteral ? "“\(s.text)”" : s.text)
                            .font(.system(size: s.isEmoji ? 24 : 16, weight: s.isPrimary ? .semibold : .regular))
                            .lineLimit(1)
                            .minimumScaleFactor(0.6)
                            .padding(.horizontal, 2)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private func toolbarIcon(_ symbol: String, label: String, compact: Bool, highlighted: Bool = false,
                             action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: compact ? 15 : 19, weight: .semibold))
                .foregroundStyle(highlighted ? model.theme.swiftUIAccent : model.theme.swiftUISecondary)
                .fixedSize()
                .padding(.horizontal, compact ? 0 : 8)   // same padding on every icon → equal gaps
                .frame(width: compact ? 31 : nil)
                .frame(maxHeight: .infinity)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }

    /// A "GIF" badge, drawn like the other line icons.
    private func gifButton(compact: Bool) -> some View {
        Button { model.onOpenGIF() } label: {
            Text("GIF")
                .font(.system(size: compact ? 9 : 11, weight: .heavy, design: .rounded))
                .lineLimit(1)
                .fixedSize()
                .foregroundStyle(model.theme.swiftUISecondary)
                .padding(.horizontal, compact ? 3 : 4)
                .padding(.vertical, compact ? 1.5 : 2)
                .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(model.theme.swiftUISecondary, lineWidth: 1.6))
                .padding(.horizontal, compact ? 0 : 8)
                .frame(width: compact ? 31 : nil)
                .frame(maxHeight: .infinity)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("GIFs")
    }

    /// From / ⇄ / To, under the translate field.
    private var languageRow: some View {
        let from = model.translateSource.isEmpty
            ? (model.detectedSource.isEmpty ? "Detect language" : "\(TranslateService.name(model.detectedSource)) (detected)")
            : TranslateService.name(model.translateSource)
        return HStack(spacing: 6) {
            languagePill(from) { model.onPickLanguage(true) }
            Button { model.onSwapLanguages() } label: {
                Image(systemName: "arrow.left.arrow.right")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(model.theme.swiftUIAccent)
                    .frame(width: 32, height: 30)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Swap languages")
            languagePill(model.translateTarget.isEmpty ? "Choose" : TranslateService.name(model.translateTarget)) {
                model.onPickLanguage(false)
            }
            Spacer(minLength: 0)
            if model.isTranslating { ProgressView().controlSize(.small).padding(.trailing, 6) }
        }
        .padding(.horizontal, 10)
    }

    private func languagePill(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Text(title).lineLimit(1).minimumScaleFactor(0.8)
                Image(systemName: "chevron.down").font(.system(size: 10, weight: .semibold))
            }
            .font(.system(size: 14, weight: .medium))
            .padding(.horizontal, 10)
            .frame(height: 30)
            .background(Capsule().fill(model.theme.swiftUIKey))
        }
        .buttonStyle(.plain)
    }

    private var gifHeader: some View {
        HStack(spacing: 8) {
            Button { model.onGIFSearch() } label: {
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass").foregroundStyle(model.theme.swiftUIAccent)
                    Text(model.gifQuery.isEmpty ? "Search GIPHY" : model.gifQuery)
                        .foregroundStyle(model.gifQuery.isEmpty ? model.theme.swiftUISecondary : model.theme.swiftUIText)
                        .lineLimit(1)
                    Spacer(minLength: 0)
                }
                .font(.system(size: 16))
                .padding(.horizontal, 12)
                .frame(height: 36)
                .background(Capsule().fill(model.theme.swiftUIKey))
                .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            if !model.gifQuery.isEmpty {
                Button { model.onClearGIFSearch() } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 18))
                        .foregroundStyle(model.theme.swiftUISecondary)
                        .frame(width: 32, height: 36)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Clear search")
            }
        }
        .padding(.horizontal, 10)
    }

    /// Live GIF results while you type a search; tap one to copy it.
    private var gifLiveRow: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                if model.gifLiveResults.isEmpty {
                    Text(model.query.isEmpty ? "Type to search GIPHY" : "Searching…")
                        .font(.footnote)
                        .foregroundStyle(model.theme.swiftUISecondary)
                        .padding(.horizontal, 12)
                }
                ForEach(model.gifLiveResults) { item in
                    AnimatedGIFView(url: item.previewURL)
                        .frame(width: max(60, min(150, 84 * item.aspect)), height: 84)
                        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                        .onTapGesture { model.onSendGIF(item) }
                        .accessibilityLabel(item.title.isEmpty ? "GIF" : item.title)
                }
            }
            .padding(.horizontal, 8)
        }
        .scrollEdgeEffectHidden(true, for: .all)
    }

    /// Asks before downloading a language pair for offline translation.
    private func downloadPrompt(_ offer: AssistantModel.DownloadOffer) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "arrow.down.circle").foregroundStyle(model.theme.swiftUIAccent)
            Text("Download \(TranslateService.name(offer.to)) for offline translation?")
                .font(.footnote)
                .lineLimit(2)
                .minimumScaleFactor(0.85)
            Spacer(minLength: 4)
            if model.isDownloading {
                ProgressView().controlSize(.small)
            } else {
                Button("Not now") { model.onDeclineDownload() }
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(model.theme.swiftUISecondary)
                    .buttonStyle(.plain)
                Button { model.onDownloadLanguage() } label: {
                    Text("Download")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 10).frame(height: 28)
                        .background(Capsule().fill(model.theme.swiftUIAccent))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 12)
    }

    /// Search box over the language list (like emoji search), plus Done.
    private func languagesHeader(source: Bool) -> some View {
        HStack(spacing: 10) {
            Button { model.onLanguageSearch() } label: {
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass").foregroundStyle(model.theme.swiftUIAccent)
                    Text(source ? "Translate from: search language or region" : "Translate to: search language or region")
                        .foregroundStyle(model.theme.swiftUISecondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                    Spacer(minLength: 0)
                }
                .font(.system(size: 15))
                .padding(.horizontal, 12)
                .frame(height: 36)
                .background(Capsule().fill(model.theme.swiftUIKey))
                .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            Button("Done") { model.onSelectLanguage(source ? model.translateSource : model.translateTarget) }
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(model.theme.swiftUIAccent)
                .buttonStyle(.plain)
        }
        .padding(.horizontal, 10)
    }

    /// Matches for the language search, shown above the keys.
    private var languageResultsRow: some View {
        let results = TranslateService.search(model.query)
        return ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                if model.languagePickSource, model.query.isEmpty {
                    languageChip("Detect language", tag: nil) { model.onSelectLanguage("") }
                }
                if results.isEmpty {
                    Text("No matching language")
                        .font(.footnote)
                        .foregroundStyle(model.theme.swiftUISecondary)
                        .padding(.horizontal, 6)
                }
                ForEach(results) { lang in
                    languageChip(lang.name, tag: TranslateService.tag(for: lang)) {
                        model.onSelectLanguage(lang.id)
                    }
                }
            }
            .padding(.horizontal, 10)
        }
        .scrollEdgeEffectHidden(true, for: .all)
    }

    private func languageChip(_ title: String, tag: String?, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Text(title).font(.system(size: 15, weight: .medium))
                if let tag {
                    Text(tag)
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(model.theme.swiftUISecondary)
                }
            }
            .padding(.horizontal, 12)
            .frame(height: 34)
            .background(Capsule().fill(model.theme.swiftUIKey))
        }
        .buttonStyle(.plain)
    }

    /// Gboard-style chip offering what you just copied.
    private var pasteChip: some View {
        Button { model.onPasteFresh() } label: {
            Label("Paste", systemImage: "doc.on.clipboard.fill")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(model.theme.swiftUIAccent)
                .padding(.horizontal, 10)
                .frame(height: 32)
                .background(Capsule().fill(model.theme.swiftUIAccent.opacity(0.15)))
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 4)
        .accessibilityLabel("Paste what you copied")
    }

    private var clipboardHeader: some View {
        HStack {
            Image(systemName: "doc.on.clipboard.fill").foregroundStyle(model.theme.swiftUIAccent)
            Text("Clipboard").font(.headline)
            Spacer()
            if model.clipItems.contains(where: { !$0.pinned }) {
                Button("Clear") { model.onClearClips() }
                    .font(.system(size: 15))
                    .foregroundStyle(model.theme.swiftUISecondary)
                    .buttonStyle(.plain)
                    .padding(.trailing, 14)
            }
            Button("Done") { model.onClose() }
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(model.theme.swiftUIAccent)
                .buttonStyle(.plain)
        }
        .padding(.horizontal, 16)
    }

    private var emojiHeader: some View {
        Button { model.onEmojiSearch() } label: {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass").foregroundStyle(model.theme.swiftUIAccent)
                Text("Search emoji").foregroundStyle(model.theme.swiftUISecondary)
                Spacer()
            }
            .font(.system(size: 16))
            .padding(.horizontal, 12)
            .frame(height: 36)
            .background(Capsule().fill(model.theme.swiftUIKey))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 10)
    }

    private var emojiResultsRow: some View {
        let results = EmojiStore.shared.search(model.query)
        return ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 2) {
                if results.isEmpty {
                    Text(model.query.isEmpty ? "Type to search emoji" : "No emoji found")
                        .font(.footnote)
                        .foregroundStyle(model.theme.swiftUISecondary)
                        .padding(.horizontal, 12)
                }
                ForEach(results, id: \.emoji) { item in
                    let shown = EmojiStore.shared.display(item, tone: model.skinTone)
                    Button { model.onInsertEmoji(shown) } label: {
                        Text(shown).font(.system(size: 28)).frame(width: 44, height: 44)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(item.name)
                }
            }
            .padding(.horizontal, 6)
        }
        .scrollEdgeEffectHidden(true, for: .all)
    }

    private var settingsHeader: some View {
        HStack {
            Image(systemName: "gearshape.fill").foregroundStyle(model.theme.swiftUIAccent)
            Text("Keyboard settings").font(.headline)
            Spacer()
            Button("Done") { model.onClose() }
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(model.theme.swiftUIAccent)
                .buttonStyle(.plain)
        }
        .padding(.horizontal, 16)
    }

    private var divider: some View {
        Rectangle().fill(model.theme.swiftUISecondary.opacity(0.35)).frame(width: 1, height: 22)
    }

    private func fieldRow(_ kind: AssistantKind) -> some View {
        let composing = { if case .composing = model.mode { return true } else { return false } }()
        return HStack(spacing: 6) {
            Button { model.onClose() } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 15, weight: .semibold))
                    .frame(width: 36, height: 36)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Close")

            // While typing, the field isn't a button, so taps can place the cursor.
            Group {
                if composing {
                    fieldBody(kind, composing: true)
                } else {
                    Button { model.onEditQuery() } label: { fieldBody(kind, composing: false) }
                        .buttonStyle(.plain)
                }
            }

            Button { composing ? model.onSubmit() : model.onEditQuery() } label: {
                Image(systemName: composing ? "arrow.up.circle.fill" : "keyboard")
                    .font(.system(size: composing ? 28 : 18, weight: .semibold))
                    .foregroundStyle(composing && model.query.isEmpty ? model.theme.swiftUISecondary : model.theme.swiftUIAccent)
                    .frame(width: 38, height: 38)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(composing && model.query.isEmpty)
            .accessibilityLabel(composing ? "Submit" : "Edit")
        }
        .padding(.horizontal, 6)
    }

    private func fieldBody(_ kind: AssistantKind, composing: Bool) -> some View {
                HStack(spacing: 6) {
                    Image(systemName: kind == .ask ? "sparkles" : kind == .translate ? "translate" : "magnifyingglass")
                        .foregroundStyle(model.theme.swiftUIAccent)
                    if model.query.isEmpty {
                        // Like a real text field: the cursor sits at the start, over the placeholder.
                        ZStack(alignment: .leading) {
                            Text(kind == .ask ? "Ask anything…" : kind == .emoji ? "Search emoji"
                                 : kind == .translate ? "Type to translate"
                                 : kind == .language ? "Search language or region"
                                 : kind == .gif ? "Search GIPHY" : "Search the web…")
                                .foregroundStyle(model.theme.swiftUISecondary)
                            if composing { Caret(color: model.theme.swiftUIAccent).offset(x: -1) }
                        }
                    } else if composing {
                        editableQuery
                    } else {
                        Text(Self.displayText(model.query))
                            .lineLimit(1)
                            .truncationMode(.head)   // show the end of long queries
                    }
                    Spacer(minLength: 0)
                }
                .font(.system(size: 16))
                .padding(.horizontal, 12)
                .frame(height: 36)
                .background(Capsule().fill(model.theme.swiftUIKey))
    }

    private static let fieldFont = UIFont.systemFont(ofSize: 16)

    /// The query with a movable cursor drawn *over* the text (it takes no space, like a real
    /// text field). Scrolls sideways only when the cursor would leave the visible area.
    /// Tap anywhere in the text to move the cursor there.
    private var editableQuery: some View {
        let full = Self.visible(model.query)
        let caretX = Self.width(Self.visible(model.queryBeforeCursor))
        return ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                Text(full)
                    .fixedSize()
                    .padding(.trailing, 6)   // room for the cursor after the last character
                    .overlay(alignment: .leading) {
                        HStack(spacing: 0) {
                            Color.clear.frame(width: max(0, caretX - 1))
                            Caret(color: model.theme.swiftUIAccent).id("caret")
                            Spacer(minLength: 0)
                        }
                        .allowsHitTesting(false)
                    }
                    .contentShape(Rectangle())
                    .onTapGesture(coordinateSpace: .local) { point in
                        let index = Self.cursorIndex(at: point.x, in: model.query)
                        if index != model.queryCursor {
                            model.queryCursor = index
                            Haptics.shared.selectionTick()
                        }
                    }
            }
            .scrollEdgeEffectHidden(true, for: .all)
            // No anchor = scroll only as much as needed to keep the cursor visible.
            .onChange(of: model.queryCursor, initial: true) { _, _ in proxy.scrollTo("caret") }
            .onChange(of: model.query) { _, _ in proxy.scrollTo("caret") }
        }
    }

    private static func width(_ s: String) -> CGFloat {
        (s as NSString).size(withAttributes: [.font: fieldFont]).width
    }

    /// Spaces keep their width when shown (SwiftUI collapses trailing ones otherwise).
    private static func visible(_ s: String) -> String {
        s.replacingOccurrences(of: " ", with: "\u{00A0}")
    }

    /// Character index closest to `x` (measured from the text's left edge).
    private static func cursorIndex(at x: CGFloat, in text: String) -> Int {
        var best = 0, bestDistance = CGFloat.infinity
        var prefix = ""
        for (i, ch) in ([Character?.none] + text.map { Optional($0) }).enumerated() {
            if let ch { prefix.append(ch) }
            let d = abs(width(visible(prefix)) - x)
            if d < bestDistance { bestDistance = d; best = i }
        }
        return best
    }

    /// SwiftUI drops trailing spaces when measuring text; non-breaking spaces keep their width.
    static func displayText(_ s: String) -> String {
        let trailing = s.reversed().prefix { $0 == " " }.count
        guard trailing > 0 else { return s }
        return s.dropLast(trailing) + String(repeating: "\u{00A0}", count: trailing)
    }

    /// Under the AI / search field: quick actions before you type a question (AI only),
    /// then suggestions and autocorrect while you type.
    @ViewBuilder private func composeAuxRow(_ kind: AssistantKind) -> some View {
        if kind == .ask, model.query.isEmpty, model.fieldHasText, !model.quickActions.isEmpty {
            chipsRow
        } else if model.showSuggestionStrip, !model.suggestions.isEmpty {
            HStack(spacing: 0) {
                ForEach(Array(model.suggestions.enumerated()), id: \.element.id) { i, s in
                    if i > 0 { divider }
                    Button { model.onSuggestion(s) } label: {
                        Text(s.isLiteral ? "“\(s.text)”" : s.text)
                            .font(.system(size: 16, weight: s.isPrimary ? .semibold : .regular))
                            .lineLimit(1)
                            .minimumScaleFactor(0.6)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 8)
        } else {
            Color.clear
        }
    }

    private var chipsRow: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(model.quickActions) { a in
                    Button { model.onQuickAction(a) } label: {
                        Label(a.title, systemImage: a.icon)
                            .font(.system(size: 13, weight: .medium))
                            .padding(.horizontal, 10)
                            .frame(height: 30)
                            .background(Capsule().fill(model.theme.swiftUIKey))
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 10)
        }
        .scrollEdgeEffectHidden(true, for: .all)
    }
}

private struct Caret: View {
    let color: Color
    @State private var on = true
    var body: some View {
        Rectangle()
            .fill(color)
            .frame(width: 2, height: 20)
            .opacity(on ? 1 : 0)
            .onAppear {
                withAnimation(.easeInOut(duration: 0.5).repeatForever()) { on = false }
            }
    }
}

// MARK: - Results panel (replaces the keys)

struct AssistantPanelView: View {
    @Bindable var model: AssistantModel

    var body: some View {
        panelContent.scrollEdgeEffectHidden(true, for: .all)
    }

    @ViewBuilder private var panelContent: some View {
        if model.mode == .settings {
            settingsPanel
        } else if model.mode == .emoji {
            EmojiPanelView(model: model)
        } else if model.mode == .clipboard {
            ClipboardPanelView(model: model)
        } else if case .languages(let source) = model.mode {
            LanguageListView(model: model, source: source)
        } else if model.mode == .gif {
            GIFPanelView(model: model)
        } else {
            answerPanel
        }
    }

    private var settingsPanel: some View {
        Form {
            if !model.hasFullAccess {
                Text("Turn on Full Access (Settings → General → Keyboard → Keyboards → Bloop) so these settings are saved.")
                    .font(.footnote)
                    .foregroundStyle(.orange)
            }
            BloopSettingsSections(onChange: model.onSettingsChanged,
                                    onHapticChange: { Haptics.shared.key() })
        }
        .scrollContentBackground(.hidden)
        .background(Color.clear)
        .environment(\.colorScheme, model.theme.isDark ? .dark : .light)
        .tint(model.theme.swiftUIAccent)
    }

    private var answerPanel: some View {
        let t = model.theme
        return VStack(spacing: 0) {
            if !model.hasFullAccess && model.kind == .search {
                notice("Web search needs Full Access: Settings → General → Keyboard → Keyboards → Bloop → Allow Full Access.")
            }
            if model.kind == .search, model.hasFullAccess { searchTabs }
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    if model.kind == .search {
                        if model.searchTab == .images { imagesContent } else { searchContent }
                    } else {
                        askContent
                    }
                }
                .padding(14)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .scrollEdgeEffectHidden(true, for: .all)
            if model.kind == .ask, !model.answer.isEmpty, !model.isWorking {
                actionBar(for: model.answer)
            }
        }
        .foregroundStyle(t.swiftUIText)
        .background(Color.clear)
        .overlay(alignment: .bottom) {
            if let msg = model.flashMessage {
                Text(msg)
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 14).padding(.vertical, 8)
                    .background(Capsule().fill(Color.black.opacity(0.8)))
                    .padding(.bottom, 60)
                    .transition(.opacity)
            }
        }
        .overlay {
            if let image = model.previewImage { imagePreview(image) }
        }
        .animation(.easeOut(duration: 0.2), value: model.flashMessage)
        .animation(.easeOut(duration: 0.2), value: model.previewImage)
    }

    // Ask

    @ViewBuilder private var askContent: some View {
        if let error = model.error {
            errorView(error)
        } else if model.answer.isEmpty {
            thinking("Thinking…")
        } else {
            Text(model.answer)
                .font(.system(size: 17))
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
            if model.isWorking { ProgressView().controlSize(.small) }
        }
    }

    private func actionBar(for text: String) -> some View {
        HStack(spacing: 10) {
            if model.transformedText != nil {
                pill("Replace", "arrow.uturn.backward", primary: true) { model.onReplace(text) }
                pill("Insert", "text.insert") { model.onInsert(text) }
            } else {
                pill("Insert", "text.insert", primary: true) { model.onInsert(text) }
            }
            pill("Copy", "doc.on.doc") { model.onCopy(text) }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }

    // Search

    @ViewBuilder private var searchContent: some View {
        if let error = model.error, model.results.isEmpty {
            errorView(error)
        } else if model.results.isEmpty {
            thinking("Searching…")
        } else {
            ForEach(model.results) { r in resultRow(r) }
            if let url = WebSearch.browserURL(for: model.query) {
                Button { model.onOpenURL(url) } label: {
                    Label("Copy Google search link", systemImage: "link")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(model.theme.swiftUIAccent)
                }
                .buttonStyle(.plain)
                .padding(.top, 4)
            }
        }
    }

    // Images

    private var searchTabs: some View {
        HStack(spacing: 8) {
            tabPill("All", "magnifyingglass", .all)
            tabPill("Images", "photo.on.rectangle", .images)
            Spacer()
        }
        .padding(.horizontal, 14)
        .padding(.top, 8)
    }

    private func tabPill(_ title: String, _ icon: String, _ tab: SearchTab) -> some View {
        let on = model.searchTab == tab
        return Button { model.onSearchTab(tab) } label: {
            Label(title, systemImage: icon)
                .font(.system(size: 14, weight: .semibold))
                .padding(.horizontal, 12)
                .frame(height: 30)
                .foregroundStyle(on ? Color.white : model.theme.swiftUIText)
                .background(Capsule().fill(on ? model.theme.swiftUIAccent : model.theme.swiftUIKey))
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder private var imagesContent: some View {
        if model.imagesLoading && model.imageResults.isEmpty {
            thinking("Finding images…")
        } else if let error = model.imagesError, model.imageResults.isEmpty {
            errorView(error)
            pill("Try again", "arrow.clockwise", small: true) { model.onRetryImages() }
        } else {
            if let note = model.imagesNote {
                Text(note).font(.caption).foregroundStyle(.orange)
            }
            Text("Tap to add · Touch and hold for options" + (model.imagesProvider.map { " · \($0)" } ?? ""))
                .font(.caption)
                .foregroundStyle(model.theme.swiftUISecondary)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 3), spacing: 6) {
                ForEach(model.imageResults) { img in imageCell(img) }
            }
            if let url = WebSearch.browserURL(for: model.query, images: true) {
                Button { model.onOpenURL(url) } label: {
                    Label("Copy Google Images link", systemImage: "link")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(model.theme.swiftUIAccent)
                }
                .buttonStyle(.plain)
                .padding(.top, 4)
            }
        }
    }

    private func imageCell(_ img: ImageResult) -> some View {
        Color.clear
            .aspectRatio(1, contentMode: .fit)
            .overlay {
                AsyncImage(url: URL(string: img.thumbnailURL)) { phase in
                    switch phase {
                    case .success(let image): image.resizable().scaledToFill()
                    case .failure: Image(systemName: "photo").foregroundStyle(model.theme.swiftUISecondary)
                    default: model.theme.swiftUIKey
                    }
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            .contentShape(RoundedRectangle(cornerRadius: 8))
            .onTapGesture { model.onSendImage(img) }
            .onLongPressGesture(minimumDuration: 0.4) {
                Haptics.shared.longPress()
                model.previewImage = img
            }
            .accessibilityLabel(img.title.isEmpty ? "Image" : img.title)
            .accessibilityHint("Double-tap to add it to your message. Touch and hold for options.")
            .accessibilityAddTraits(.isButton)
    }

    private func imagePreview(_ img: ImageResult) -> some View {
        ZStack {
            Color.black.opacity(0.55)
                .ignoresSafeArea()
                .onTapGesture { model.previewImage = nil }
            VStack(spacing: 10) {
                AsyncImage(url: URL(string: img.thumbnailURL)) { phase in
                    if case .success(let image) = phase {
                        image.resizable().scaledToFit()
                    } else {
                        ProgressView().tint(.white)
                    }
                }
                .frame(maxHeight: 150)
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                Text(img.source.isEmpty ? img.title : "\(img.title) · \(img.source)")
                    .font(.caption)
                    .foregroundStyle(.white.opacity(0.85))
                    .lineLimit(1)
                HStack(spacing: 10) {
                    pill("Copy image", "doc.on.doc", primary: true) {
                        model.onCopyImage(img)
                        model.previewImage = nil
                    }
                    pill("Copy link", "link") {
                        if let u = URL(string: img.pageURL) { model.onOpenURL(u) }
                        model.previewImage = nil
                    }
                    pill("Cancel", "xmark") { model.previewImage = nil }
                }
                .padding(.horizontal, 20)
            }
            .padding(12)
        }
        .transition(.opacity)
    }

    private func resultRow(_ r: SearchResult) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Button {
                if let u = URL(string: r.url) { model.onOpenURL(u) }
            } label: {
                VStack(alignment: .leading, spacing: 2) {
                    Text(r.source).font(.caption2).foregroundStyle(model.theme.swiftUISecondary)
                    Text(r.title).font(.subheadline.weight(.semibold)).lineLimit(1)
                    Text(r.snippet).font(.footnote).foregroundStyle(model.theme.swiftUISecondary).lineLimit(2)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            Button { model.onInsert(r.url) } label: {
                Image(systemName: "link.badge.plus")
                    .font(.system(size: 16))
                    .foregroundStyle(model.theme.swiftUIAccent)
                    .frame(width: 36, height: 36)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Insert link")
            Button { if let u = URL(string: r.url) { model.onOpenURL(u) } } label: {
                Image(systemName: "doc.on.doc")
                    .font(.system(size: 15))
                    .foregroundStyle(model.theme.swiftUISecondary)
                    .frame(width: 30, height: 36)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Copy link")
        }
    }

    // Shared bits

    /// Loader centred in the panel.
    private func thinking(_ text: String) -> some View {
        VStack(spacing: 10) {
            ProgressView()
            Text(text).font(.subheadline).foregroundStyle(model.theme.swiftUISecondary)
        }
        .frame(maxWidth: .infinity)
        .containerRelativeFrame(.vertical, alignment: .center) { height, _ in max(height - 28, 60) }
    }

    private func errorView(_ text: String) -> some View {
        Label(text, systemImage: "exclamationmark.triangle")
            .font(.subheadline)
            .foregroundStyle(model.theme.swiftUISecondary)
    }

    private func notice(_ text: String) -> some View {
        Text(text)
            .font(.caption)
            .padding(8)
            .frame(maxWidth: .infinity)
            .background(Color.orange.opacity(0.2))
    }

    private func pill(_ title: String, _ icon: String, primary: Bool = false, small: Bool = false,
                      action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: icon)
                .font(.system(size: small ? 13 : 15, weight: .semibold))
                .padding(.horizontal, small ? 10 : 14)
                .frame(height: small ? 28 : 38)
                .frame(maxWidth: small ? nil : .infinity)
                .foregroundStyle(primary ? Color.white : model.theme.swiftUIText)
                .background(Capsule().fill(primary ? model.theme.swiftUIAccent : model.theme.swiftUIKey))
        }
        .buttonStyle(.plain)
    }
}


// MARK: - Translate language list

struct LanguageListView: View {
    @Bindable var model: AssistantModel
    let source: Bool

    var body: some View {
        let selected = source ? model.translateSource : model.translateTarget
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                if source {
                    row("Detect language", code: "", selected: selected.isEmpty)
                }
                ForEach(TranslateService.available) { lang in
                    row(lang.name, code: lang.id, selected: lang.id == selected,
                        tag: TranslateService.tag(for: lang))
                }
            }
            .padding(.vertical, 4)
        }
        .scrollEdgeEffectHidden(true, for: .all)
        .foregroundStyle(model.theme.swiftUIText)
    }

    private func row(_ title: String, code: String, selected: Bool, tag: String? = nil) -> some View {
        Button { model.onSelectLanguage(code) } label: {
            HStack {
                Text(title).font(.system(size: 16))
                if let tag {
                    Text(tag)
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(model.theme.swiftUISecondary)
                        .padding(.horizontal, 6).padding(.vertical, 2)
                        .background(Capsule().strokeBorder(model.theme.swiftUISecondary.opacity(0.5)))
                }
                Spacer()
                if selected { Image(systemName: "checkmark").foregroundStyle(model.theme.swiftUIAccent) }
            }
            .padding(.horizontal, 18)
            .frame(height: 42)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
