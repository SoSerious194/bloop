import SwiftUI

/// Gboard-style emoji picker: scrolling grid with category headers, category tabs at the
/// bottom (ABC on the left, backspace on the right), recents, and long-press skin tones.
struct EmojiPanelView: View {
    @Bindable var model: AssistantModel
    private let store = EmojiStore.shared

    @State private var visibleSection: String?
    @State private var position = ScrollPosition()
    @State private var tonePicker: EmojiItem?

    private let columns = Array(repeating: GridItem(.flexible(), spacing: 0), count: 8)

    // Fixed heights so the grid's layout is known up front: no height guesses that get
    // corrected mid-scroll (which made scrolling jitter and snap back).
    private static let rowHeight: CGFloat = 44
    private static let headerHeight: CGFloat = 32
    private static let emptyHeight: CGFloat = 46

    private var sections: [EmojiCategory] {
        let recents = model.recentEmoji.compactMap { e -> EmojiItem? in
            // Recents keep the exact emoji used (including its tone).
            guard let base = store.item(for: e) else { return nil }
            return EmojiItem(emoji: e, name: base.name, variants: [])
        }
        // Always first, so the picker opens on your most-used emoji (like the system keyboards).
        let mostUsed = EmojiCategory(id: EmojiStore.recentsID, name: "Most used", icon: "clock", items: recents)
        return [mostUsed] + store.categories
    }

    /// Where each section starts, from the fixed heights above.
    private static func offsets(_ sections: [EmojiCategory]) -> [CGFloat] {
        var y: CGFloat = 0
        return sections.map { section in
            defer {
                let rows = (section.items.count + 7) / 8
                y += headerHeight + (section.items.isEmpty ? emptyHeight : CGFloat(rows) * rowHeight)
            }
            return y
        }
    }

    var body: some View {
        let t = model.theme
        let sections = sections
        VStack(spacing: 0) {
            ZStack(alignment: .top) {
                grid(sections)
                if let item = tonePicker { toneBar(item) }
            }
            tabBar(sections)
        }
        .foregroundStyle(t.swiftUIText)
        .background(Color.clear)
    }

    // MARK: Grid

    private func grid(_ sections: [EmojiCategory]) -> some View {
        let offsets = Self.offsets(sections)
        return ScrollView {
            LazyVGrid(columns: columns, spacing: 0) {
                ForEach(sections) { section in
                    Section {
                        // Ids must be unique across the whole grid: an emoji in "Most used" is
                        // also in its own category, and with the same id twice the grid left
                        // the second one blank.
                        ForEach(section.items, id: Self.itemID(in: section)) { item in cell(item) }
                    } header: {
                        header(section)
                    }
                }
            }
            .padding(.horizontal, 4)
        }
        .scrollPosition($position)
        // iOS 26's soft scroll-edge blur looked like a shadow over the first heading.
        .scrollEdgeEffectHidden(true, for: .all)
        // Only reports a change when the section under the top edge changes, so scrolling
        // doesn't re-render the panel every frame.
        .onScrollGeometryChange(for: String?.self) { geo in
            let y = geo.contentOffset.y + geo.contentInsets.top + 1
            let i = offsets.lastIndex { $0 <= y } ?? 0
            return sections.indices.contains(i) ? sections[i].id : nil
        } action: { _, id in
            if let id, id != visibleSection { visibleSection = id }
        }
        .onAppear { visibleSection = sections.first?.id }
    }

    private static func itemID(in section: EmojiCategory) -> KeyPath<EmojiItem, String> {
        section.id == EmojiStore.recentsID ? \.recentID : \.emoji
    }

    private func header(_ section: EmojiCategory) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(section.name)
                .font(.caption.weight(.semibold))
                .foregroundStyle(model.theme.swiftUISecondary)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
                .padding(.bottom, 6)
                .frame(height: Self.headerHeight)
            if section.items.isEmpty {
                Text("The emoji you use most will show up here.")
                    .font(.footnote)
                    .foregroundStyle(model.theme.swiftUISecondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .frame(height: Self.emptyHeight)
            }
        }
        .padding(.horizontal, 8)
    }

    private func jump(to id: String, in sections: [EmojiCategory]) {
        guard let i = sections.firstIndex(where: { $0.id == id }) else { return }
        tonePicker = nil
        position.scrollTo(y: Self.offsets(sections)[i])
        visibleSection = id
    }

    private func cell(_ item: EmojiItem) -> some View {
        let shown = store.display(item, tone: model.skinTone)
        return Text(shown)
            .font(.system(size: 30))
            .frame(maxWidth: .infinity)
            .frame(height: Self.rowHeight)
            .contentShape(Rectangle())
            .onTapGesture {
                tonePicker = nil
                model.onInsertEmoji(shown)
            }
            .onLongPressGesture(minimumDuration: 0.35) {
                guard !item.variants.isEmpty else { return }
                Haptics.shared.longPress()
                tonePicker = item
            }
            .accessibilityLabel(item.name)
            .accessibilityAddTraits(.isButton)
    }

    /// Skin-tone choices for one emoji; picking one also makes it the default tone.
    private func toneBar(_ item: EmojiItem) -> some View {
        HStack(spacing: 2) {
            ForEach(Array(([item.emoji] + item.variants).enumerated()), id: \.offset) { i, e in
                Text(e)
                    .font(.system(size: 32))
                    .frame(width: 46, height: 50)
                    .background(RoundedRectangle(cornerRadius: 8)
                        .fill(i == model.skinTone ? model.theme.swiftUIAccent.opacity(0.25) : .clear))
                    .contentShape(Rectangle())
                    .onTapGesture {
                        model.onSkinTone(i)
                        tonePicker = nil
                        model.onInsertEmoji(e)
                    }
            }
        }
        .padding(6)
        .background(RoundedRectangle(cornerRadius: 14).fill(model.theme.swiftUIKey).shadow(radius: 6))
        .padding(.top, 8)
        .transition(.scale.combined(with: .opacity))
    }

    // MARK: Bottom bar

    private func tabBar(_ sections: [EmojiCategory]) -> some View {
        HStack(spacing: 0) {
            Button { model.onClose() } label: {
                Text("ABC")
                    .font(.system(size: 15, weight: .semibold))
                    .frame(width: 50, height: 40)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Back to letters")

            ForEach(sections) { section in
                let selected = visibleSection == section.id
                Button { jump(to: section.id, in: sections) } label: {
                    Image(systemName: section.icon)
                        .font(.system(size: 15, weight: selected ? .bold : .regular))
                        .foregroundStyle(selected ? model.theme.swiftUIAccent : model.theme.swiftUISecondary)
                        .frame(maxWidth: .infinity, minHeight: 40)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(section.name)
            }

            RepeatButton(action: model.onEmojiBackspace) {
                Image(systemName: "delete.left")
                    .font(.system(size: 17, weight: .medium))
                    .frame(width: 50, height: 40)
            }
            .accessibilityLabel("Delete")
        }
        .padding(.horizontal, 2)
        .padding(.bottom, 2)
    }
}

/// A button that fires once on touch-down and then repeats while held (for backspace).
struct RepeatButton<Label: View>: View {
    let action: () -> Void
    @ViewBuilder let label: () -> Label
    @State private var timer: Timer?
    @State private var pressed = false

    var body: some View {
        label()
            .contentShape(Rectangle())
            .opacity(pressed ? 0.5 : 1)
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { _ in
                        guard !pressed else { return }
                        pressed = true
                        action()
                        timer = Timer.scheduledTimer(withTimeInterval: 0.42, repeats: false) { _ in
                            MainActor.assumeIsolated {
                                timer = Timer.scheduledTimer(withTimeInterval: 0.07, repeats: true) { _ in
                                    MainActor.assumeIsolated { action() }
                                }
                            }
                        }
                    }
                    .onEnded { _ in
                        pressed = false
                        timer?.invalidate()
                        timer = nil
                    }
            )
    }
}
