import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// 带话附的那张图（面板和 ⌘V 监听共用）
final class VisitComposeAttachment: ObservableObject {
    @Published var image: NSImage?
}

/// 写带话面板开着时监听 ⌘V：剪贴板里是图（截图）、不是字，就附上这张图，不往输入框里粘
final class VisitComposePasteWatcher {
    private let attachment: VisitComposeAttachment
    private var monitor: Any?

    init(attachment: VisitComposeAttachment) {
        self.attachment = attachment
    }

    func start(for panel: NSWindow) {
        stop()
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self, weak panel] event in
            guard let self, let panel, event.window === panel,
                  event.modifierFlags.intersection(.deviceIndependentFlagsMask) == .command,
                  event.charactersIgnoringModifiers == "v",
                  let image = Self.pastedImage() else { return event }
            self.attachment.image = image
            return nil
        }
    }

    func stop() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
    }

    /// 剪贴板里有图、而且不是一段字（复制了字就照常粘贴到输入框）
    private static func pastedImage() -> NSImage? {
        let board = NSPasteboard.general
        if board.string(forType: .string) != nil { return nil }
        if let urls = board.readObjects(forClasses: [NSURL.self],
                                        options: [.urlReadingContentsConformToTypes: ["public.image"]]) as? [URL],
           let url = urls.first {
            return NSImage(contentsOf: url)
        }
        return NSImage(pasteboard: board)
    }
}

/// 写带话面板里的「附图」一行：添加 / 换 / 移除一张图；对方版本太旧时只说明一句
struct VisitComposeImageRow: View {
    @ObservedObject var attachment: VisitComposeAttachment
    /// 对方收得了图
    let allowsImage: Bool
    /// 选好图之后（让输入框重新拿到焦点）
    let onChosen: () -> Void

    var body: some View {
        if !allowsImage {
            PaperArt.label("🖼 对方的 CoolCat 版本较旧，带话附不了图")
                .font(.system(size: 11))
                .foregroundColor(.secondary)
        } else if let image = attachment.image {
            // 高度固定：附图前后面板不变高（面板大小只在弹出时按内容算一次）
            HStack(alignment: .center, spacing: 10) {
                Image(nsImage: image)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .frame(maxWidth: 120, maxHeight: 72)
                    .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .stroke(Color.primary.opacity(0.15), lineWidth: 1))
                VStack(alignment: .leading, spacing: 4) {
                    Text("附了一张图，会压缩后发过去")
                        .font(.system(size: 11))
                        .foregroundColor(.secondary)
                    HStack(spacing: 10) {
                        Button("换一张…", action: chooseImage)
                        Button("移除") { attachment.image = nil }
                    }
                    .buttonStyle(PlainButtonStyle())
                    .font(.system(size: 11.5))
                    .foregroundColor(.accentColor)
                }
                Spacer()
            }
            .frame(height: Self.imageRowHeight)
        } else {
            HStack(spacing: 8) {
                Button(action: chooseImage) {
                    PaperArt.label("🖼 添加图片…").font(.system(size: 11.5))
                }
                Text("也可以直接 ⌘V 粘贴截图，或把图拖进来")
                    .font(.system(size: 10.5))
                    .foregroundColor(.secondary)
                Spacer()
            }
            .frame(height: Self.imageRowHeight)
        }
    }

    private static let imageRowHeight: CGFloat = 72

    private func chooseImage() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.message = "选一张图让小猫带过去"
        guard panel.runModal() == .OK, let url = panel.url, let image = NSImage(contentsOf: url) else { return }
        attachment.image = image
        onChosen()
    }

    /// 拖进来的图（访达里的图片文件、浏览器里拖出来的图）
    static func acceptDrop(_ providers: [NSItemProvider], into attachment: VisitComposeAttachment) -> Bool {
        guard let provider = providers.first else { return false }
        if #available(macOS 13.0, *), provider.canLoadObject(ofClass: NSImage.self) {
            _ = provider.loadObject(ofClass: NSImage.self) { object, _ in
                guard let image = object as? NSImage else { return }
                DispatchQueue.main.async { attachment.image = image }
            }
            return true
        }
        _ = provider.loadObject(ofClass: NSURL.self) { object, _ in
            guard let url = object as? URL, let image = NSImage(contentsOf: url) else { return }
            DispatchQueue.main.async { attachment.image = image }
        }
        return true
    }
}
