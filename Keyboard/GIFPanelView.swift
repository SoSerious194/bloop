import ImageIO
import SwiftUI
import UIKit

/// GIPHY-powered GIF & sticker picker (replaces the keys, like the emoji panel).
struct GIFPanelView: View {
    @Bindable var model: AssistantModel

    private let columns = [GridItem(.flexible(), spacing: 6), GridItem(.flexible(), spacing: 6)]

    var body: some View {
        VStack(spacing: 0) {
            content
            bottomBar
        }
        .foregroundStyle(model.theme.swiftUIText)
        .overlay(alignment: .bottom) {
            if let msg = model.flashMessage {
                Text(msg)
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.white)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 14).padding(.vertical, 8)
                    .background(Capsule().fill(Color.black.opacity(0.85)))
                    .padding(.bottom, 52)
                    .transition(.opacity)
            }
        }
        .animation(.easeOut(duration: 0.2), value: model.flashMessage)
    }

    @ViewBuilder private var content: some View {
        if !model.hasFullAccess {
            message("GIFs need Full Access: Settings → General → Keyboard → Keyboards → Bloop → Allow Full Access.")
        } else if !GiphyService.hasKey {
            message("Add a free GIPHY key in the Bloop app (GIFs section) to browse and search GIFs.")
        } else if model.gifLoading && model.gifResults.isEmpty {
            ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if let error = model.gifError, model.gifResults.isEmpty {
            message(error)
        } else if model.gifResults.isEmpty {
            message(model.gifTab == .recent ? "GIFs you send show up here." : "No GIFs found.")
        } else {
            ScrollView {
                LazyVGrid(columns: columns, spacing: 6) {
                    ForEach(model.gifResults) { item in
                        AnimatedGIFView(url: item.previewURL)
                            .frame(height: 104)
                            .frame(maxWidth: .infinity)
                            .background(item.isSticker ? Color.clear : model.theme.swiftUIKey)
                            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                            .contentShape(Rectangle())
                            .onTapGesture { model.onSendGIF(item) }
                            .accessibilityLabel(item.title.isEmpty ? "GIF" : item.title)
                            .accessibilityHint("Copies the GIF so you can paste it")
                            .accessibilityAddTraits(.isButton)
                    }
                }
                .padding(8)
            }
            .scrollEdgeEffectHidden(true, for: .all)
        }
    }

    private func message(_ text: String) -> some View {
        Text(text)
            .font(.subheadline)
            .foregroundStyle(model.theme.swiftUISecondary)
            .multilineTextAlignment(.center)
            .padding(24)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var bottomBar: some View {
        HStack(spacing: 0) {
            Button { model.onClose() } label: {
                Text("ABC").font(.system(size: 15, weight: .semibold)).frame(width: 50, height: 40)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Back to letters")
            tab("GIFs", "photo.on.rectangle", .gifs)
            tab("Stickers", "face.smiling", .stickers)
            tab("Recent", "clock", .recent)
            Spacer(minLength: 0)
            Text("Powered by GIPHY")
                .font(.system(size: 9, weight: .semibold))
                .foregroundStyle(model.theme.swiftUISecondary)
                .padding(.trailing, 4)
            RepeatButton(action: model.onEmojiBackspace) {
                Image(systemName: "delete.left").font(.system(size: 17, weight: .medium)).frame(width: 46, height: 40)
            }
            .accessibilityLabel("Delete")
        }
        .padding(.horizontal, 2)
        .padding(.bottom, 2)
    }

    private func tab(_ title: String, _ icon: String, _ t: AssistantModel.GIFTab) -> some View {
        let on = model.gifTab == t
        return Button { model.onGIFTab(t) } label: {
            Image(systemName: icon)
                .font(.system(size: 15, weight: on ? .bold : .regular))
                .foregroundStyle(on ? model.theme.swiftUIAccent : model.theme.swiftUISecondary)
                .frame(width: 46, height: 40)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
    }
}

// MARK: - Animated GIF

/// Plays a GIF frame by frame with ImageIO (no full decode of every frame into memory),
/// which matters inside a keyboard's tight memory limit.
struct AnimatedGIFView: UIViewRepresentable {
    let url: String

    func makeUIView(context: Context) -> GIFImageView {
        let v = GIFImageView()
        v.contentMode = .scaleAspectFill
        v.clipsToBounds = true
        return v
    }

    func updateUIView(_ view: GIFImageView, context: Context) { view.load(url) }

    static func dismantleUIView(_ view: GIFImageView, coordinator: ()) { view.stop() }
}

final class GIFImageView: UIImageView {
    private var current: String?
    private var token = UUID()
    private var task: Task<Void, Never>?

    // Let SwiftUI decide the size, not the GIF's pixel size.
    override var intrinsicContentSize: CGSize { CGSize(width: UIView.noIntrinsicMetric, height: UIView.noIntrinsicMetric) }

    func load(_ url: String) {
        guard url != current else { return }
        stop()
        current = url
        let myToken = UUID()
        token = myToken
        task = Task { @MainActor [weak self] in
            guard let data = await GiphyService.previewData(url), !Task.isCancelled,
                  let self, self.token == myToken else { return }
            CGAnimateImageDataWithBlock(data as CFData, nil) { [weak self] _, image, stop in
                MainActor.assumeIsolated {
                    guard let self, self.token == myToken, self.window != nil || self.image == nil else {
                        stop.pointee = true
                        return
                    }
                    self.image = UIImage(cgImage: image)
                }
            }
        }
    }

    func stop() {
        task?.cancel()
        token = UUID()   // ends any running animation block
        current = nil
        image = nil
    }
}
