import AppKit
import SwiftUI
import UniformTypeIdentifiers

// MARK: - Compose Mode

enum VisitComposeMode {
    /// allowsImage：对方版本够新，收得了带话附图
    case note(peerID: String, peerName: String, initialStyle: VisitNoteStyle = .envelope, allowsImage: Bool = false)
    case reply(visitorID: UUID, guestName: String, incomingNote: String?)
}

// MARK: - Controller

/// 给同事带话或给来串门的猫回话时弹出的轻量悬浮输入框
final class VisitComposeController: NSObject, NSWindowDelegate {
    private var panel: NSPanel?
    private var onCloseCallback: (() -> Void)?
    private let attachment = VisitComposeAttachment()
    private lazy var pasteWatcher = VisitComposePasteWatcher(attachment: attachment)

    /// - Parameter onSubmit: 写的话（只附了图时可能是空串）、样式、附的图
    func present(mode: VisitComposeMode, onSubmit: @escaping (String, VisitNoteStyle, NSImage?) -> Void,
                 onClose: (() -> Void)? = nil) {
        finishCloseCallback()
        onCloseCallback = onClose
        attachment.image = nil

        let hostPanel: NSPanel
        if let existing = panel {
            hostPanel = existing
        } else {
            let created = NSPanel(
                contentRect: NSRect(x: 0, y: 0, width: 396, height: 260),
                styleMask: [.titled, .closable, .fullSizeContentView],
                backing: .buffered,
                defer: false
            )
            created.level = .floating
            created.isReleasedWhenClosed = false
            created.titlebarAppearsTransparent = true
            created.titleVisibility = .hidden
            created.hidesOnDeactivate = false
            created.delegate = self
            panel = created
            hostPanel = created
        }

        let view = VisitComposeView(
            mode: mode,
            attachment: attachment,
            onSubmit: { [weak self] text, style, image in
                self?.closeAndNotify(after: { onSubmit(text, style, image) })
            },
            onCancel: { [weak self] in
                self?.dismiss()
            }
        )
        let hosting = NSHostingView(rootView: view)
        hostPanel.contentView = hosting
        let fit = hosting.fittingSize
        hostPanel.setContentSize(NSSize(width: 396, height: max(220, fit.height)))

        let screen = NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? NSScreen.main
        if let visible = screen?.visibleFrame {
            let size = hostPanel.frame.size
            let origin = CGPoint(
                x: visible.midX - size.width / 2,
                y: visible.midY - size.height / 2 + 40
            )
            hostPanel.setFrameOrigin(origin)
        } else {
            hostPanel.center()
        }

        NSApp.activate(ignoringOtherApps: true)
        hostPanel.makeKeyAndOrderFront(nil)
        if case .note(_, _, _, true) = mode { pasteWatcher.start(for: hostPanel) }
    }

    func dismiss() {
        panel?.orderOut(nil)
        finishCloseCallback()
    }

    func windowWillClose(_ notification: Notification) {
        finishCloseCallback()
    }

    private func closeAndNotify(after action: () -> Void) {
        panel?.orderOut(nil)
        action()
        finishCloseCallback()
    }

    private func finishCloseCallback() {
        pasteWatcher.stop()
        attachment.image = nil
        let cb = onCloseCallback
        onCloseCallback = nil
        cb?()
    }
}

// MARK: - SwiftUI View

private struct VisitComposeView: View {
    let mode: VisitComposeMode
    @ObservedObject var attachment: VisitComposeAttachment
    let onSubmit: (String, VisitNoteStyle, NSImage?) -> Void
    let onCancel: () -> Void

    @State private var text = ""
    @State private var focusTrigger = 1
    @State private var selectedStyle: VisitNoteStyle

    init(mode: VisitComposeMode, attachment: VisitComposeAttachment,
         onSubmit: @escaping (String, VisitNoteStyle, NSImage?) -> Void, onCancel: @escaping () -> Void) {
        self.mode = mode
        self.attachment = attachment
        self.onSubmit = onSubmit
        self.onCancel = onCancel
        if case .note(_, _, let initialStyle, _) = mode {
            _selectedStyle = State(initialValue: initialStyle)
        } else {
            _selectedStyle = State(initialValue: .envelope)
        }
    }

    private var presets: [String] { CatSettings.shared.visitNotes }

    private var cleanedText: String? { VisitLetter.cleanNonEmpty(text) }

    private var cleanedCount: Int { cleanedText?.count ?? 0 }

    private var isReplyMode: Bool {
        if case .reply = mode { return true }
        return false
    }

    private var primaryTitle: String {
        switch mode {
        case .note:
            switch selectedStyle {
            case .envelope: return "💌 带话出发"
            case .fullScreen: return "📜 送大信纸"
            case .urgent: return "🚨 加急出发"
            }
        case .reply:
            return "让它带回去"
        }
    }

    /// 只附了图、没写字也能发（带话写成「给你带了一张图」）
    private var primaryDisabled: Bool {
        cleanedText == nil && attachment.image == nil
    }

    /// 写带话、而且对方收得了图
    private var allowsImage: Bool {
        if case .note(_, _, _, let allows) = mode { return allows }
        return false
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            headerSection

            if !isReplyMode {
                stylePickerSection
            }

            VStack(alignment: .trailing, spacing: 4) {
                AutoFocusTextField(
                    text: $text,
                    placeholder: isReplyMode ? "写一句让小猫带回去的话…" : "写一句让小猫带过去的话（最多 \(VisitLetter.maxLength) 字）",
                    focusTrigger: focusTrigger,
                    onSubmit: submitIfAllowed,
                    onCancel: onCancel
                )
                .frame(height: 24)

                Text("\(cleanedCount)/\(VisitLetter.maxLength)")
                    .font(.system(size: 10.5))
                    .foregroundColor(.secondary)
            }

            imageSection

            presetSection

            HStack {
                Spacer()
                Button("取消", action: onCancel)
                    .keyboardShortcut(.cancelAction)
                Button(action: submitIfAllowed) { PaperArt.label(primaryTitle) }
                    .disabled(primaryDisabled)
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(EdgeInsets(top: 26, leading: 18, bottom: 16, trailing: 18))
        .frame(width: 396)
        .onDrop(of: [UTType.image, UTType.fileURL], isTargeted: nil) { providers in
            allowsImage && VisitComposeImageRow.acceptDrop(providers, into: attachment)
        }
    }

    @ViewBuilder
    private var headerSection: some View {
        switch mode {
        case .note(_, let peerName, _, _):
            VStack(alignment: .leading, spacing: 3) {
                Text("让「\(CatProfile.mine.displayName)」给「\(peerName)」带话")
                    .font(.system(size: 13.5, weight: .semibold))
                PaperArt.label(styleDescription)
                    .font(.system(size: 11.5))
                    .foregroundColor(selectedStyle == .urgent ? Color(red: 0.85, green: 0.22, blue: 0.19) : .secondary)
            }
        case .reply(_, let guestName, let incomingNote):
            VStack(alignment: .leading, spacing: 6) {
                Text("给来串门的「\(guestName)」回话")
                    .font(.system(size: 13.5, weight: .semibold))
                if let incomingNote, !incomingNote.isEmpty {
                    Text("它带话说：「\(incomingNote)」")
                        .font(.system(size: 11.5))
                        .foregroundColor(.secondary)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 6)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(
                            RoundedRectangle(cornerRadius: 7, style: .continuous)
                                .fill(Color.primary.opacity(0.06))
                        )
                }
            }
        }
    }

    private var styleDescription: String {
        switch selectedStyle {
        case .envelope: return "小猫叼着信封送过去，在对方头顶自动翻盖拆开展示"
        case .fullScreen: return "小猫跑过去坐下，在对方屏幕上铺开一张大信纸展示"
        case .urgent: return "🚨 在对方屏幕上连续弹出大片加急气泡占满屏幕，直到对方点收起或回话"
        }
    }

    private var stylePickerSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("带话样式")
                .font(.system(size: 11.5, weight: .medium))
                .foregroundColor(.secondary)
            HStack(spacing: 6) {
                ForEach(VisitNoteStyle.allCases, id: \.self) { style in
                    let active = selectedStyle == style
                    let tint = style == .urgent ? Color(red: 0.85, green: 0.22, blue: 0.19) : Color.accentColor
                    Button(action: { selectedStyle = style }) {
                        PaperArt.label(style.title)
                            .font(.system(size: 11.5, weight: active ? .semibold : .regular))
                            .lineLimit(1)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .frame(maxWidth: .infinity)
                            .background(
                                RoundedRectangle(cornerRadius: 7, style: .continuous)
                                    .fill(active ? tint.opacity(0.18) : Color.primary.opacity(0.06))
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 7, style: .continuous)
                                    .stroke(active ? tint.opacity(0.75) : Color.clear, lineWidth: 1)
                            )
                            .foregroundColor(active ? tint : .primary)
                    }
                    .buttonStyle(PlainButtonStyle())
                }
            }
        }
    }

    /// 写带话时的「附图」一行（回话不附图）
    @ViewBuilder
    private var imageSection: some View {
        if !isReplyMode {
            VisitComposeImageRow(attachment: attachment, allowsImage: allowsImage) { focusTrigger += 1 }
        }
    }

    private var presetSection: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack {
                Text("常用带话")
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundColor(.secondary)
                Spacer()
                if !presets.isEmpty {
                    Button(action: pickRandomPreset) {
                        PaperArt.label("🎲 随机一句")
                            .font(.system(size: 11.5))
                    }
                    .buttonStyle(PlainButtonStyle())
                    .foregroundColor(.accentColor)
                }
            }

            if presets.isEmpty {
                Text("可在「设置 → 互动 → 串门」里添加常用带话")
                    .font(.system(size: 11))
                    .foregroundColor(.secondary)
            } else {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 130), spacing: 6)], alignment: .leading, spacing: 6) {
                    ForEach(presets, id: \.self) { phrase in
                        Button(action: { selectPreset(phrase) }) {
                            Text(phrase)
                                .font(.system(size: 11.5))
                                .lineLimit(1)
                                .truncationMode(.tail)
                                .padding(.horizontal, 9)
                                .padding(.vertical, 4)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(
                                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                                        .fill(text == phrase ? Color.accentColor.opacity(0.18) : Color.primary.opacity(0.06))
                                )
                                .overlay(
                                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                                        .stroke(text == phrase ? Color.accentColor.opacity(0.55) : Color.clear, lineWidth: 1)
                                )
                        }
                        .buttonStyle(PlainButtonStyle())
                    }
                }
            }
        }
    }

    private func selectPreset(_ phrase: String) {
        text = phrase
        focusTrigger += 1
    }

    private func pickRandomPreset() {
        guard !presets.isEmpty else { return }
        let pool = presets.count > 1 ? presets.filter { $0 != text } : presets
        if let picked = pool.randomElement() {
            text = picked
            focusTrigger += 1
        }
    }

    private func submitIfAllowed() {
        guard !primaryDisabled else { return }
        onSubmit(cleanedText ?? "", selectedStyle, allowsImage ? attachment.image : nil)
    }
}
