import SwiftUI

/// Gboard-style emoji picker: scrolling grid with category headers, category tabs at the
/// bottom (ABC on the left, backspace on the right), recents, and long-press skin tones.
struct EmojiPanelView: View {
    @Bindable var model: AssistantModel
    private let store = EmojiStore.shared

    @State private var visibleSection: String?
    @State private var jumpTarget: String?
    @State private var tonePicker: EmojiItem?

    private let columns = Array(repeating: GridItem(.flexible(), spacing: 0), count: 8)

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

    var body: some View {
        let t = model.theme
        VStack(spacing: 0) {
            ZStack(alignment: .top) {
                grid
                if let item = tonePicker { toneBar(item) }
            }
            tabBar
        }
        .foregroundStyle(t.swiftUIText)
        .background(Color.clear)
    }

    // MARK: Grid

    private var grid: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 4) {
                    ForEach(sections) { section in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(section.name)
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(model.theme.swiftUISecondary)
                                .padding(.horizontal, 12)
                                .padding(.top, 10)
                            if section.items.isEmpty {
                                Text("The emoji you use most will show up here.")
                                    .font(.footnote)
                                    .foregroundStyle(model.theme.swiftUISecondary)
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 14)
                            } else {
                                LazyVGrid(columns: columns, spacing: 0) {
                                    ForEach(section.items, id: \.emoji) { item in cell(item) }
                                }
                                .padding(.horizontal, 4)
                            }
                        }
                        .id(section.id)
                    }
                }
                .scrollTargetLayout()
            }
            // iOS 26's soft scroll-edge blur looked like a shadow over the first heading.
            .scrollEdgeEffectHidden(true, for: .all)
            .onScrollTargetVisibilityChange(idType: String.self, threshold: 0.05) { ids in
                if let first = ids.first { visibleSection = first }
            }
            .onChange(of: jumpTarget) { _, target in
                guard let target else { return }
                proxy.scrollTo(target, anchor: .top)
                visibleSection = target
                jumpTarget = nil
            }
            .onAppear { visibleSection = sections.first?.id }
        }
    }

    private func cell(_ item: EmojiItem) -> some View {
        let shown = store.display(item, tone: model.skinTone)
        return Text(shown)
            .font(.system(size: 30))
            .frame(maxWidth: .infinity, minHeight: 44)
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

    private var tabBar: some View {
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
                Button { jumpTarget = section.id } label: {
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
