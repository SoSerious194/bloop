import SwiftUI

/// Gboard-style clipboard: pinned clips first, then recent ones, as tappable cards.
struct ClipboardPanelView: View {
    @Bindable var model: AssistantModel

    private let columns = [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)]

    var body: some View {
        let t = model.theme
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                if !model.hasFullAccess {
                    notice("Turn on Full Access (Settings → General → Keyboard → Keyboards → Bloop) to use the clipboard.")
                } else if !BloopSettings.clipboardHistory {
                    notice("Clipboard history is off. Turn it on in keyboard settings → Clipboard.")
                }
                let pinned = model.clipItems.filter(\.pinned)
                let recent = model.clipItems.filter { !$0.pinned }
                if model.clipItems.isEmpty, model.hasFullAccess {
                    empty
                }
                if !pinned.isEmpty { section("Pinned", pinned) }
                if !recent.isEmpty { section("Recent", recent) }
            }
            .padding(10)
        }
        .scrollEdgeEffectHidden(true, for: .top)
        .foregroundStyle(t.swiftUIText)
        .background(Color.clear)
        .overlay(alignment: .bottom) {
            if let msg = model.flashMessage {
                Text(msg)
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.white)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 14).padding(.vertical, 8)
                    .background(Capsule().fill(Color.black.opacity(0.85)))
                    .padding(12)
                    .transition(.opacity)
            }
        }
        .animation(.easeOut(duration: 0.2), value: model.flashMessage)
    }

    private var empty: some View {
        VStack(spacing: 8) {
            Image(systemName: "doc.on.clipboard")
                .font(.system(size: 30))
                .foregroundStyle(model.theme.swiftUISecondary)
            Text("Copy text or images in any app, then open \(Image(systemName: "doc.on.clipboard")) to find them here.")
                .font(.subheadline)
                .multilineTextAlignment(.center)
            Text("Tap a clip to paste it. Pin it to keep it. Unpinned clips disappear after 1 hour.")
                .font(.caption)
                .foregroundStyle(model.theme.swiftUISecondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 24)
    }

    private func section(_ title: String, _ items: [ClipItem]) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.caption.weight(.semibold))
                .foregroundStyle(model.theme.swiftUISecondary)
            LazyVGrid(columns: columns, spacing: 8) {
                ForEach(items) { card($0) }
            }
        }
    }

    private func card(_ item: ClipItem) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            if item.isImage {
                Group {
                    if let thumb = ClipboardStore.shared.thumbnail(for: item) {
                        Image(uiImage: thumb).resizable().scaledToFill()
                    } else {
                        Image(systemName: "photo").font(.system(size: 24))
                            .foregroundStyle(model.theme.swiftUISecondary)
                    }
                }
                .frame(maxWidth: .infinity, minHeight: 84, maxHeight: 84)
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                .accessibilityLabel("Copied image")
            } else {
                Text(item.text)
                    .font(.system(size: 14))
                    .lineLimit(4)
                    .frame(maxWidth: .infinity, minHeight: 58, alignment: .topLeading)
            }
            HStack(spacing: 0) {
                Text(item.date, format: .relative(presentation: .numeric, unitsStyle: .abbreviated))
                    .font(.caption2)
                    .foregroundStyle(model.theme.swiftUISecondary)
                    .lineLimit(1)
                Spacer(minLength: 4)
                iconButton(item.pinned ? "pin.fill" : "pin", label: item.pinned ? "Unpin" : "Pin",
                           highlighted: item.pinned) { model.onPinClip(item.id) }
                iconButton("trash", label: "Delete") { model.onDeleteClip(item.id) }
            }
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(model.theme.swiftUIKey))
        .contentShape(RoundedRectangle(cornerRadius: 12))
        .onTapGesture { model.onPasteClip(item) }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        .accessibilityHint("Pastes this clip")
    }

    private func iconButton(_ symbol: String, label: String, highlighted: Bool = false,
                            action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 13))
                .foregroundStyle(highlighted ? model.theme.swiftUIAccent : model.theme.swiftUISecondary)
                .frame(width: 30, height: 26)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }

    private func notice(_ text: String) -> some View {
        Text(text)
            .font(.footnote)
            .padding(8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 8).fill(Color.orange.opacity(0.2)))
    }
}
